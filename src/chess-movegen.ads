--  Move generation (pseudo-legal, then legality by "own king not attacked
--  after the move"), make/unmake with incremental Zobrist keys, and perft.
with Interfaces;
with Chess.Types; use Chess.Types;
with Chess.Board; use Chess.Board;

package Chess.Movegen is

   Max_Moves : constant := 256;
   subtype Move_Count is Natural range 0 .. Max_Moves;
   type Move_Array is array (1 .. Max_Moves) of Move;

   type Move_List is record
      Items : Move_Array;
      Count : Move_Count;
   end record;

   function Is_Attacked (P : Position; S : Square; By : Color) return Boolean
     with Pre => Is_On_Board (S);

   function In_Check (P : Position; C : Color) return Boolean is
     (Is_Attacked (P, P.Kings (C), Opponent (C)))
     with Pre => Is_On_Board (P.Kings (C));

   procedure Generate_Pseudo (P : Position; L : out Move_List);

   --  P is used for make/unmake and is unchanged on return.
   procedure Generate_Legal (P : in out Position; L : out Move_List)
     with Post => P = P'Old;

   type Undo_Info is record
      Captured : Piece;
      Castling : Castling_Rights;
      Has_EP   : Boolean;
      EP       : Square;
      Halfmove : Halfmove_Count;
      Fullmove : Fullmove_Count;
      Key      : Interfaces.Unsigned_64;
   end record;

   procedure Make_Move (P : in out Position; M : Move; U : out Undo_Info)
     with Pre => Is_On_Board (M.From) and then Is_On_Board (M.To)
                 and then P.Cells (M.From) /= Empty
                 and then Color_Of (P.Cells (M.From)) = P.Side,
          Post => P.Side = Opponent (P'Old.Side);

   procedure Unmake_Move (P : in out Position; M : Move; U : Undo_Info)
     with Pre => Is_On_Board (M.From) and then Is_On_Board (M.To)
                 and then P.Cells (M.To) /= Empty;

   --  Leaf count of the legal move tree. With Check_Keys, every node also
   --  checks the incremental key against Full_Key (slow; for tests).
   procedure Perft
     (P : in out Position; Depth : Natural; Nodes : out Interfaces.Unsigned_64;
      Check_Keys : Boolean := False)
     with Post => P = P'Old;

   --  Index of M in L, or 0.
   function Find (L : Move_List; From, To : Square; Promo : Piece) return Move_Count;

end Chess.Movegen;
