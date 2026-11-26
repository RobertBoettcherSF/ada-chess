--  Board position, FEN in and out, and a stand-in board hash.
with Interfaces;
with Chess.Types; use Chess.Types;
with Chess.Zobrist;

package Chess.Board is

   type Board_Array is array (Square) of Piece;

   type Castling_Rights is record
      White_King_Side  : Boolean;
      White_Queen_Side : Boolean;
      Black_King_Side  : Boolean;
      Black_Queen_Side : Boolean;
   end record;

   subtype Halfmove_Count is Natural range 0 .. 9_999;
   subtype Fullmove_Count is Positive range 1 .. 9_999;

   type King_Squares is array (Color) of Square;

   type Position is record
      Cells     : Board_Array;
      Side      : Color;
      Castling  : Castling_Rights;
      Has_EP    : Boolean;          --  an en-passant target square exists
      EP        : Square;           --  meaningful only when Has_EP
      Halfmove  : Halfmove_Count;
      Fullmove  : Fullmove_Count;
      Kings     : King_Squares;
      Key       : Interfaces.Unsigned_64;  --  Zobrist key, kept by Make/Unmake
   end record;

   function Mask_Of (C : Castling_Rights) return Chess.Zobrist.Castle_Mask is
     ((if C.White_King_Side then 1 else 0) + (if C.White_Queen_Side then 2 else 0)
      + (if C.Black_King_Side then 4 else 0) + (if C.Black_Queen_Side then 8 else 0));

   --  Zobrist key computed from scratch.
   function Full_Key (P : Position) return Interfaces.Unsigned_64;

   --  One king per side at Kings (C), no pawns on ranks 1 and 8,
   --  off-board cells empty, en-passant target on rank 3 or 6,
   --  Key equals Full_Key.
   function Is_Valid (P : Position) return Boolean;

   function Start_Position return Position
     with Post => Is_Valid (Start_Position'Result);

   function Piece_At (P : Position; S : Square) return Piece
     with Pre => Is_On_Board (S);

   Max_FEN : constant := 100;
   subtype FEN_Length is Natural range 0 .. Max_FEN;

   type FEN_Text is record
      Data : String (1 .. Max_FEN);
      Len  : FEN_Length;
   end record;

   type FEN_Status is
     (OK, Too_Long, Bad_Fields, Bad_Placement, Bad_Side, Bad_Castling,
      Bad_EP, Bad_Counter, Bad_Position);

   --  On any status other than OK, P is the start position.
   procedure Set_FEN
     (Text : String; P : out Position; Status : out FEN_Status)
     with Post => Is_Valid (P);

   function Get_FEN (P : Position) return FEN_Text
     with Pre => Is_Valid (P);

   --  The Zobrist key.
   function Board_Hash (P : Position) return Interfaces.Unsigned_64
     with Pre => Is_Valid (P);

   Start_FEN : constant String :=
     "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

end Chess.Board;
