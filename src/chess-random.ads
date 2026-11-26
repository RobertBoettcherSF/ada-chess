--  Seeded pseudo-random numbers (splitmix64). The state is passed in;
--  no hidden globals, no wall clock.
with Interfaces; use Interfaces;

package Chess.Random with Pure is

   procedure Next (State : in out Unsigned_64; Value : out Unsigned_64);

   --  Uniform-ish pick in 1 .. Count.
   procedure Pick
     (State : in out Unsigned_64; Count : Positive; Index : out Positive)
     with Post => Index <= Count;

end Chess.Random;
