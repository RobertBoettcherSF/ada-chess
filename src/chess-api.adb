with Chess.Types; use Chess.Types;

package body Chess.API is

   use type Interfaces.Integer_32;
   use type Interfaces.Unsigned_64;

   --  The one game state owned by the API. Set by Init (no elaboration code).
   Game : Chess.Board.Position;

   Text : aliased String (1 .. Chess.Board.Max_FEN) := [others => ' '];

   procedure Init is
   begin
      Game := Chess.Board.Start_Position;
   end Init;

   function Piece_At (Sq : Interfaces.Integer_32) return Interfaces.Integer_32 is
   begin
      if Sq not in 0 .. 127 or else not Is_On_Board (Square (Sq)) then
         return -1;
      end if;
      return Interfaces.Integer_32
        (Piece'Pos (Chess.Board.Piece_At (Game, Square (Sq))));
   end Piece_At;

   function Side_To_Move return Interfaces.Integer_32 is
     (Color'Pos (Game.Side));

   function Fen_Len return Interfaces.Integer_32 is
      F : constant Chess.Board.FEN_Text := Chess.Board.Get_FEN (Game);
   begin
      for K in 1 .. F.Len loop
         Text (K) := F.Data (K);
      end loop;
      return Interfaces.Integer_32 (F.Len);
   end Fen_Len;

   function Fen_Ptr return System.Address is
     (Text'Address);

   function Hash_Hi return Interfaces.Unsigned_32 is
     (Interfaces.Unsigned_32
        (Interfaces.Shift_Right (Chess.Board.Board_Hash (Game), 32)));

   function Hash_Lo return Interfaces.Unsigned_32 is
     (Interfaces.Unsigned_32
        (Chess.Board.Board_Hash (Game) and 16#FFFF_FFFF#));

   function Version return Interfaces.Integer_32 is
     (Version_Major * 100 + Version_Minor);

   function Current return Chess.Board.Position is (Game);

end Chess.API;
