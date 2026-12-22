"""Reduce read-only DPI intervals and edge events, rejecting ambiguous records."""
from collections import Counter, defaultdict, deque
from bisect import bisect_right
from pathlib import Path
import re
import numpy as np

def validate_intervals(intervals,start,end):
    cursor=start
    for a,b,*_ in intervals:
        assert cursor<=a<=b<=end,(cursor,a,b,end)
        cursor=b

def parse_calls(log):
    stack=[]
    calls=defaultdict(list)
    for line in log.splitlines():
        if not line.startswith('R1 '): continue
        _,t,tag,x,y,z=line.split()
        t=int(t)
        if tag.startswith('+'):
            stack.append((tag[1:],t,int(x),int(y),int(z)))
        elif tag.startswith('-'):
            name,start,a,b,c=stack.pop()
            assert name==tag[1:] and start<=t,(name,tag)
            calls[name].append((start,t,a,b,c,tuple(s[0] for s in stack)))
        else:
            calls[tag].append((t,int(x)))
    assert not stack
    return calls

def labels(name,addr,stack):
    if name=='dpi_delay_ticks': return 'delay','poll_delay'
    if name.startswith('dpi_ddr_'): return ('ddr_in' if name.endswith('write') else 'ddr_out'),'service'
    basic='read' if 'read' in name else 'write'
    if 'nma_spad_alloc_bytes' in stack or 'nma_spad_alloc_release' in stack:
        return basic,'guard'
    if addr>=65536:
        if not stack and addr in (74844,75104): return basic,'kv_canary'
        role='cmd_slot' if addr<65536+8192 else 'cpl_slot' if addr<65536+9280 else 'payload'
    else:
        role={140:'cmd_head',156:'cpl_tail',160:'doorbell',200:'cmd_tail',204:'cpl_head',
              208:'queue_status',360:'event',180:'dma_status',4:'status'}.get(addr,'dma_cfg' if addr>=176 else 'control')
    return basic,role

def host_view(calls,start,end):
    names=['unknown']
    leaves=[]
    for name,spans in calls.items():
        if not name.startswith('dpi_'): continue
        for a,b,x,y,z,stack in spans:
            if a>=end or b<=start: continue
            kind,role=labels(name,x,stack)
            key=(kind,role,stack[-1] if stack else 'outside')
            if key not in names: names.append(key)
            leaves.append((a,b,names.index(key),x,y))
    leaves.sort()
    validate_intervals(leaves,start,end)
    host=np.zeros(end-start,dtype=np.int16)
    for a,b,idx,_,_ in leaves: host[a-start:b-start]=idx
    names[0]=('unknown','unknown','unknown')
    return host,names,leaves

def match_response(queue,t,owner):
    assert queue and queue.popleft()==(t-2,owner),(t,owner)

def transactions(path):
    events=defaultdict(list)
    pending=deque()
    read_meta=deque()
    reads=defaultdict(deque)
    writes=deque()
    responses=defaultdict(deque)
    bursts=[]
    ports=defaultdict(Counter)
    last={}
    lanes=['desc','cpl','core','line','banked','dma','dma_line']
    grants=[]
    losses=[]
    last_tick=-1
    rr=0
    order=[(3,2,4,6,5),(4,6,5,3,2),(6,5,3,2,4)]
    with path.open() as f:
        config=next(f).strip()
        for line in f:
            tick,kind,*v=line.split()
            t=int(tick)
            if kind=='P':
                req=int(v[0],16)
                valid=req&127
                grant=req>>7
                owner,read=int(v[1]),int(v[2])
                assert t>last_tick and grant.bit_count()==1 and grant&valid,(t,req)
                last_tick=t
                i=grant.bit_length()-1
                assert owner==[0,1,2,2,3,4,4][i]
                assert not (valid&1 and i!=0 or valid&2 and not valid&1 and i!=1)
                if not valid&3:
                    chosen=next(x for x in order[rr] if valid>>x&1)
                    assert i==chosen,(t,i,chosen,rr)
                    rr={2:1,3:1,4:2,5:0,6:0}[i]
                addr=int(v[4])
                port=lanes[i]
                mask=15 if i in (3,4,6) else 1<<((addr>>2)&3)
                size=16 if mask==15 else 4
                payload=size if read else int(v[3],16).bit_count()
                p=ports[port]
                p['valid']+=1
                p['grant']+=1
                p['ready']+=1
                if not read: p['write_strobe_'+v[3]]+=1
                p['read_B' if read else 'write_B']+=payload
                p['physical_B']+=size
                p['reads']+=read
                for bank in range(4): p[f'bank{bank}']+=mask>>bank&1
                grants.append((t,i,addr,read,payload))
                if read: pending.append((t,owner))
                denied=valid^grant
                while denied:
                    j=denied.bit_length()-1
                    denied^=1<<j
                    loser=lanes[j]
                    other=15 if j in (3,4,6) else 1<<int(v[5 if j==2 else 6]) if j in (2,5) else None
                    clash='unknown' if other is None else 'shared' if other&mask else 'disjoint'
                    losses.append((t,port,loser,clash))
                    q=ports[loser]
                    q['valid']+=1
                    q['denied']+=1
                    prev,count=last.get(j,(-2,0))
                    count=count+1 if prev==t-1 else 1
                    last[j]=(t,count)
                    q['max_wait']=max(q['max_wait'],count)
            elif kind=='R':
                # Tag 3 uses the dedicated bank parity path, not the scalar parity bus.
                if v[0]=='3': ports['banked']['scalar_error_unused_'+v[1]]+=1
                else: assert v[1]=='0'
                match_response(pending,t,int(v[0]))
                events['response'].append((t,int(v[0])))
            elif kind=='A':
                read_meta.append((t,int(v[0])))
                assert grants[-1][:2]==(t,4)
                events[kind].append((t,int(v[0]),int(v[1]),grants[-1][2]))
            elif kind=='B':
                match_response(read_meta,t,int(v[0]))
            elif kind in ('ar','aw'):
                ident,length,size,addr=map(int,v)
                length+=1
                assert (addr%4096)+length*(1<<size)<=4096 and length<=32
                item=dict(channel=kind,id=ident,addr=addr,beats=length,size=1<<size,issue=t,seen=0,valid_B=0)
                bursts.append(item)
                if kind=='ar':
                    assert ident!=0
                    reads[ident].append(item)
                    item['outstanding']=sum(map(len,reads.values()))
                else: writes.append(item)
            elif kind in ('r','w'):
                if kind=='r':
                    ident,end,err=map(int,v)
                    assert not err
                    q=reads[ident]
                    valid=q[0]['size']
                else:
                    valid,end=map(int,v)
                    q=writes
                item=q[0]
                item.setdefault('first',t)
                item['valid_B']+=valid
                item['seen']+=1
                assert bool(end)==(item['seen']==item['beats'])
                if end:
                    item['last']=t
                    q.popleft()
                    if kind=='w': responses[item['id']].append(item)
            elif kind=='b':
                ident,err=map(int,v)
                assert not err
                responses[ident].popleft()['response']=t
            else:
                radix=16 if kind=='S' else 10
                events[kind].append((t,*(int(x,radix) for x in v)))
    assert not pending and not read_meta and not writes and not any(reads.values()) and not any(responses.values())
    return config,events,ports,grants,losses,bursts

def state_view(events,start,end):
    s=np.array(events['S'],dtype=np.int64)
    assert s[0,0]<=start and (np.diff(s[:,0])>0).all()
    idx=np.searchsorted(s[:,0],np.arange(start,end),side='right')-1
    return s[idx,1:].astype(np.uint16).T

def engine(op):
    if op==96: return 7
    if op in [48,49]: return 3
    if op in [67,68]: return 6
    if 50<=op<=57: return 4
    return 0

def identities(items):
    outstanding={}
    for row in items:
        ident=row['task']
        assert outstanding.get(ident,-1)<=row['launch'],row
        outstanding[ident]=row['retire']

def descriptors(events,calls,leaves,names,grants,start,end):
    def ev(tag): return [x for x in events[tag] if start<=x[0]<end]
    queues=ev('Q')
    pubs=[];visible=[];consumed=[];doors=[]
    tail=head=cpl=0
    for t,newtail,newhead,newcpl,bell,size in queues:
        if bell: doors.append(t)
        while tail!=newtail:
            pubs.append((t,tail))
            tail=(tail+1)%size
        while head!=newhead:
            consumed.append(t)
            head=(head+1)%size
        while cpl!=newcpl:
            visible.append(t)
            cpl=(cpl+1)%size
    done=defaultdict(deque)
    for t,bits in ev('E'):
        for i in range(8):
            if bits>>i&1: done[i].append(t)
    writes=[(a,b,x,y) for a,b,k,x,y in leaves if names[k][1]=='cmd_slot']
    submits=[a for a,b,n,*_ in calls['submit_batch'] if start<=a<end for _ in range(n)]
    records=[]
    by_engine=defaultdict(list)
    for seq,group in enumerate(zip(ev('F'),ev('D'),ev('I'),ev('L'),ev('C'),ev('T'),pubs,visible,consumed,submits,strict=True)):
        (fetch,),decode,issue,launch,cpl,ret,(pub,slot),vis,consume,begin=group
        t,task,op,m,n,k,length,flags,src0,src1,bias,dst=launch
        assert decode[1:3]==(task,op) and task==issue[1]==cpl[1] and ret[1]==1,group
        words=writes[seq*16:seq*16+16]
        assert len(words)==16 and words[0][3]>>16==task and words[0][2]==65536+64*slot
        eng=engine(op)
        finish=done[eng].popleft()
        assert begin<=words[-1][1]<=pub<=fetch<=decode[0]<=issue[0]<=t<=finish<=cpl[0]<=ret[0]<=vis<=consume,group
        bell=next((d for d in doors if pub<=d<=fetch),None)
        row=dict(epoch=1,seq=seq,task=task,slot=slot,wrap=seq//queues[0][-1],op=op,engine=eng,m=m,n=n,k_words=k,length=length,
                 flags=flags,src0=src0,src1=src1,bias=bias,dst=dst,wait=decode[3],signal=decode[4],clear=decode[5],
                 submit=begin,slot_end=words[-1][1],publish=pub,doorbell=bell,fetch=fetch,decode=decode[0],
                 issue=issue[0],launch=t,done=finish,cpl_start=cpl[0],retire=ret[0],visible=vis,consume=consume)
        records.append(row)
        by_engine[eng].append(row)
    assert len(writes)==16*len(records) and not any(done.values())
    identities(records)
    for eng,items in by_engine.items():
        index=0
        for t,i,addr,read,size in grants:
            if index>=len(items): break
            if (i in (5,6)) != (eng==7) or i<2: continue
            while index<len(items) and items[index]['done']<t: index+=1
            if index<len(items) and items[index]['launch']<=t:
                row=items[index]
                row.setdefault('first_spad',t)
                row['last_spad']=t
                field='read_B' if read else 'write_B'
                row[field]=row.get(field,0)+size
    return records
