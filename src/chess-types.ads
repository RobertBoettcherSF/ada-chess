--  Basic chess types. The board uses 0x88 squares: index = rank * 16 + file;
--  a square is on the board when (index and 16#88#) = 0.
package Chess.Types with Pure is

   type Color is (White, Black);

   type Piece_Kind is (Pawn, Knight, Bishop, Rook, Queen, King);

   --  Piece'Pos is the host ABI code: 0 empty, 1 .. 6 white, 7 .. 12 black.
   type Piece is
     (Empty,
      W_Pawn, W_Knight, W_Bishop, W_Rook, W_Queen, W_King,
      B_Pawn, B_Knight, B_Bishop, B_Rook, B_Queen, B_King);

   subtype Real_Piece is Piece range W_Pawn .. B_King;

   type Square is range 0 .. 127;

   subtype File_Index is Integer range 0 .. 7;
   subtype Rank_Index is Integer range 0 .. 7;

   function Is_On_Board (S : Square) return Boolean is
     (Integer (S) mod 16 < 8);

   function File_Of (S : Square) return File_Index is
     (Integer (S) mod 16)
     with Pre => Is_On_Board (S);

   function Rank_Of (S : Square) return Rank_Index is
     (Integer (S) / 16)
     with Pre => Is_On_Board (S);

   function Make_Square (F : File_Index; R : Rank_Index) return Square is
     (Square (R * 16 + F))
     with Post => Is_On_Board (Make_Square'Result)
                  and then File_Of (Make_Square'Result) = F
                  and then Rank_Of (Make_Square'Result) = R;

   function Color_Of (P : Real_Piece) return Color is
     (if P <= W_King then White else Black);

   function Kind_Of (P : Real_Piece) return Piece_Kind is
     (Piece_Kind'Val
        ((Piece'Pos (P) - 1) mod 6));

   function Make_Piece (C : Color; K : Piece_Kind) return Real_Piece is
     (Piece'Val (1 + Piece_Kind'Pos (K) + (if C = White then 0 else 6)))
     with Post => Color_Of (Make_Piece'Result) = C
                  and then Kind_Of (Make_Piece'Result) = K;

   function Opponent (C : Color) return Color is
     (if C = White then Black else White);

   --  A move. Promo is Empty unless the move promotes a pawn.
   type Move_Kind is
     (Quiet, Capture, Double_Push, En_Passant, Castle_King, Castle_Queen);

   type Move is record
      From  : Square;
      To    : Square;
      Kind  : Move_Kind;
      Promo : Piece;
   end record;

   --  Scores in centipawns; mate scores live near the ends of this range.
   type Centipawns is range -32_000 .. 32_000;

end Chess.Types;
