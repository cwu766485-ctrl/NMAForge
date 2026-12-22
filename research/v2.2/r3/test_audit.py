import unittest
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).parents[1]))
from observe import validate_intervals,identities,parse_calls
from analyze import span_fits,lifecycle_ok
class Audit(unittest.TestCase):
    def test_unclosed_call(self):
        with self.assertRaises(AssertionError):parse_calls('R1 3 +submit_batch 1 0 0')
    def test_overlap(self):
        with self.assertRaises(AssertionError):validate_intervals([(1,5),(4,6)],1,8)
    def test_id_reuse(self):
        with self.assertRaises(AssertionError):identities([dict(task=1,launch=3,retire=9),dict(task=1,launch=8,retire=12)])
    def test_missing_child(self):
        with self.assertRaises(ValueError):list(zip(range(16),range(15),strict=True))
    def test_address_wrap(self):
        with self.assertRaises(AssertionError):span_fits(2**32-4,64,2**32)
    def test_fake_PASS(self):
        with self.assertRaises(AssertionError):lifecycle_ok('[SW_VAL_PASS]')
if __name__=='__main__':unittest.main()
