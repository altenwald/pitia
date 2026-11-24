---- MODULE Queue ----
EXTENDS Naturals, Sequences
CONSTANT Capacity
VARIABLE queue
Init == queue = <<>>
Enqueue(x) == /\ Len(queue) < Capacity
              /\ queue' = Append(queue, x)
Dequeue == /\ Len(queue) > 0
           /\ queue' = Tail(queue)
Next == (\E x \in 0..3 : Enqueue(x)) \/ Dequeue
Bounded == Len(queue) <= Capacity
====
