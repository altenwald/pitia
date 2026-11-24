---- MODULE Counter ----
EXTENDS Naturals
VARIABLE count
Init == count = 0
Increment == count' = count + 1
Next == Increment
NonNegative == [](count >= 0)
Monotonic == [][count' >= count]_count
====
