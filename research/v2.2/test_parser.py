import unittest
from collections import deque
from observe import identities, match_response, parse_calls, validate_intervals
from analyze import single

class Audit(unittest.TestCase):
    def test_duplicate(self):
        with self.assertRaises(AssertionError):
            single('[X] n=1\n[X] n=1','X')
    def test_response(self):
        match_response(deque([(4,3)]),6,3)
        with self.assertRaises(AssertionError):
            match_response(deque([(4,3)]),7,3)
        with self.assertRaises(AssertionError):
            match_response(deque(),6,3)
    def test_ids(self):
        items=[dict(task=65535,launch=4,retire=9),dict(task=1,launch=6,retire=12),dict(task=65535,launch=13,retire=20)]
        identities(items)
        items[-1]['launch']=8
        with self.assertRaises(AssertionError):
            identities(items)
    def test_boundaries(self):
        validate_intervals([(0,2),(2,5)],0,5)
        for bad in [[(-1,1)],[(0,2),(1,3)],[(4,6)]]:
            with self.assertRaises(AssertionError):
                validate_intervals(bad,0,5)
    def test_missing_exit(self):
        with self.assertRaises(AssertionError):
            parse_calls('R1 1 +dpi_read32_checked 4 0 0')
if __name__=='__main__': unittest.main()
