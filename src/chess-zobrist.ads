--  Zobrist keys as pure functions (splitmix64 of a fixed index), so there
--  are no tables to fill at elaboration time.
with Interfaces; use Interfaces;
with Chess.Types; use Chess.Types;

package Chess.Zobrist with Pure is

   function Mix (X : Unsigned_64) return Unsigned_64;

   function Piece_Key (P : Real_Piece; S : Square) return Unsigned_64 is
     (Mix (Unsigned_64 (Piece'Pos (P)) * 128 + Unsigned_64 (S)));

   subtype Castle_Mask is Natural range 0 .. 15;

   function Castle_Key (M : Castle_Mask) return Unsigned_64 is
     (Mix (3_000 + Unsigned_64 (M)));

   function EP_Key (F : File_Index) return Unsigned_64 is
     (Mix (4_000 + Unsigned_64 (F)));

   function Side_Key return Unsigned_64 is (Mix (5_000));

end Chess.Zobrist;
