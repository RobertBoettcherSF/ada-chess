--  Short algebraic notation (SAN), e.g. Nf3, exd5, O-O, e8=Q+, Qh5#.
with Chess.Types; use Chess.Types;
with Chess.Board; use Chess.Board;
with Chess.Movegen; use Chess.Movegen;

package Chess.Notation is

   Max_SAN : constant := 8;
   subtype SAN_Length is Natural range 0 .. Max_SAN;

   type SAN_Text is record
      Data : String (1 .. Max_SAN);
      Len  : SAN_Length;
   end record;

   --  Legal must be the legal moves of P, and M one of them.
   --  P is used for make/unmake (check and mate suffix) and is unchanged.
   procedure To_SAN
     (P : in out Position; Legal : Move_List; M : Move; Text : out SAN_Text)
     with Post => P = P'Old and then Text.Len >= 2;

end Chess.Notation;
