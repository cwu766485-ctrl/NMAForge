import json
import sys

def measure(base, new):
    if min(base, new) <= 0:
        raise ValueError("cycles must be positive")
    return dict(saved=base-new, drop_pct=100*(base-new)/base,
                speedup=base/new, pass5=20*(base-new)>=base,
                max_cycles_5pct=19*base//20,
                min_freq_ratio_5pct=20*new/(19*base))

def audit(a, b, c, d):
    assert (a-b)+(b-d) == (a-c)+(c-d) == a-d
    return dict(h1_old=measure(a,b), h1_new=measure(c,d),
                data_old=measure(a,c), data_fused=measure(b,d),
                total=measure(a,d), interaction=(c-d)-(a-b))

if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        assert audit(100,90,80,74)["interaction"] == -4
        assert measure(645519,613243)["pass5"]
        assert not measure(645519,613244)["pass5"]
        assert measure(637452,605579)["pass5"]
        assert not measure(637452,605580)["pass5"]
        assert measure(683823,645519)["saved"] == 38304
        assert measure(675756,637452)["saved"] == 38304
        print("selftest PASS")
    elif len(sys.argv) == 5:
        print(json.dumps(audit(*map(int,sys.argv[1:])), indent=2))
    else:
        sys.exit("usage: python3 audit_pair.py T00 T01 T10 T11")
