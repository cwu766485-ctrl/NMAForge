"""Negative checks for missing, duplicated and cross-paired records."""
import unittest
from collect import agree,pairs,obs,defaultdict,task

class Audit(unittest.TestCase):
    def test_missing(self):
        with self.assertRaises(AssertionError):pairs({task(0,506):{}},defaultdict(list))
    def test_repeated_row(self):
        with self.assertRaises(AssertionError):agree([{},{}],[{}],'')
    def test_wrong_seed(self):
        with self.assertRaises(AssertionError):agree([dict(seed=1)],[dict(seed=2)],'seed')
    def test_reused_id(self):
        with self.assertRaises(AssertionError):obs.identities([dict(task=4,launch=1,retire=21),dict(task=4,launch=20,retire=40)])
    def test_overlap(self):
        with self.assertRaises(AssertionError):obs.validate_intervals([(0,10),(9,20)],0,20)
    def test_lost_entry(self):
        with self.assertRaises(AssertionError):obs.parse_calls('R1 11 +submit_batch 16 0 0')
if __name__=='__main__':unittest.main()
