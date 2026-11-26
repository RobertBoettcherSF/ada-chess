with Chess.Types; use Chess.Types;
with Chess.Board;
with Chess.Notation;
with Chess.Movegen;

package body Chess.API is

   --  The one game owned by the API. Set by Init / New_Game.
   G : Chess.Game.Game_State;

   Text : aliased String (1 .. Chess.Board.Max_FEN) := [others => ' '];

   function On_Board (Sq : Integer_32) return Boolean is
     (Sq in 0 .. 127 and then Is_On_Board (Square (Sq)));

   function Clamp (V, Lo, Hi : Integer_32) return Integer_32 is
     (Integer_32'Max (Lo, Integer_32'Min (Hi, V)));

   procedure Init is
   begin
      Chess.Game.New_Game (G, 1, 10 * 60 * 1_000);
   end Init;

   procedure New_Game (Seed : Integer_32; Base_Ms : Integer_32) is
   begin
      Chess.Game.New_Game
        (G, Unsigned_64 (Unsigned_32'Mod (Seed)),
         Natural (Clamp (Base_Ms, 1_000, Chess.Game.Max_Clock)));
   end New_Game;

   function Piece_At (Sq : Integer_32) return Integer_32 is
     (if On_Board (Sq) then Piece'Pos (G.View.Cells (Square (Sq))) else -1);

   function Side_To_Move return Integer_32 is (Color'Pos (G.View.Side));

   function In_Check return Integer_32 is
     (if Chess.Movegen.In_Check (G.View, G.View.Side) then 1 else 0);

   function King_Square (Side : Integer_32) return Integer_32 is
     (Integer_32 (G.View.Kings (if Side = 0 then White else Black)));

   function Fen_Len return Integer_32 is
      F : constant Chess.Board.FEN_Text := Chess.Board.Get_FEN (G.View);
   begin
      for K in 1 .. F.Len loop
         Text (K) := F.Data (K);
      end loop;
      return Integer_32 (F.Len);
   end Fen_Len;

   function SAN (N : Integer_32) return Integer_32 is
   begin
      if N < 1 or else N > Integer_32 (G.Plies) then
         return 0;
      end if;
      declare
         S : constant Chess.Notation.SAN_Text := G.SANs (Positive (N));
      begin
         for K in 1 .. S.Len loop
            Text (K) := S.Data (K);
         end loop;
         return Integer_32 (S.Len);
      end;
   end SAN;

   function Text_Ptr return System.Address is (Text'Address);

   function Hash_Hi return Unsigned_32 is
     (Unsigned_32 (Shift_Right (G.View.Key, 32)));

   function Hash_Lo return Unsigned_32 is
     (Unsigned_32 (G.View.Key and 16#FFFF_FFFF#));

   function Version return Integer_32 is
     (Version_Major * 100 + Version_Minor);

   procedure Set_Auto (Side : Integer_32; On : Integer_32) is
   begin
      Chess.Game.Set_Auto (G, (if Side = 0 then White else Black), On /= 0);
   end Set_Auto;

   function Toggle_Run return Integer_32 is
   begin
      Chess.Game.Toggle_Run (G);
      return Running;
   end Toggle_Run;

   function Running return Integer_32 is (if G.Running then 1 else 0);

   function Tick (Ms : Integer_32) return Integer_32 is
      Changed : Boolean;
   begin
      Chess.Game.Tick (G, Natural (Clamp (Ms, 0, Chess.Game.Max_Tick)), Changed);
      return (if Changed then 1 else 0);
   end Tick;

   function Click (Sq : Integer_32) return Integer_32 is
      Changed : Boolean;
   begin
      if not On_Board (Sq) then
         return 0;
      end if;
      Chess.Game.Click (G, Square (Sq), Changed);
      return (if Changed then 1 else 0);
   end Click;

   function Selected return Integer_32 is (Integer_32 (G.Selected));

   function Is_Target (Sq : Integer_32) return Integer_32 is
     (if On_Board (Sq) and then Chess.Game.Is_Target (G, Square (Sq)) then 1 else 0);

   function Clock (Side : Integer_32) return Integer_32 is
     (Integer_32 (G.Clock (if Side = 0 then White else Black)));

   function Status return Integer_32 is
     (Chess.Game.Status_Kind'Pos (G.Status));

   function Plies return Integer_32 is (Integer_32 (G.Plies));

   function View_Ply return Integer_32 is (Integer_32 (G.View_Ply));

   procedure Navigate (Cmd : Integer_32) is
   begin
      if Cmd in 0 .. 3 then
         Chess.Game.Navigate (G, Chess.Game.Nav_Command'Val (Cmd));
      end if;
   end Navigate;

   function Last_From return Integer_32 is
     (if G.View_Ply = 0 then -1 else Integer_32 (G.Moves (G.View_Ply).From));

   function Last_To return Integer_32 is
     (if G.View_Ply = 0 then -1 else Integer_32 (G.Moves (G.View_Ply).To));

   function Legal_Count return Integer_32 is (Integer_32 (G.Legal.Count));

   function Seed return Integer_32 is
     (Integer_32 (G.Seed and 16#7FFF_FFFF#));

   function State return Chess.Game.Game_State is (G);

end Chess.API;
