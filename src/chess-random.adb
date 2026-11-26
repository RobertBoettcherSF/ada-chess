with Chess.Zobrist;

package body Chess.Random is

   procedure Next (State : in out Unsigned_64; Value : out Unsigned_64) is
   begin
      State := State + 1;
      Value := Chess.Zobrist.Mix (State * 16#2545_F491_4F6C_DD1D#);
   end Next;

   procedure Pick
     (State : in out Unsigned_64; Count : Positive; Index : out Positive)
   is
      V : Unsigned_64;
   begin
      Next (State, V);
      Index := Positive (V mod Unsigned_64 (Count)) + 1;
   end Pick;

end Chess.Random;
