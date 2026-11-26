with Chess.Types; use Chess.Types;
with Chess.Board;
with Chess.Notation;
with Chess.Movegen;
with Chess.Fitness; use Chess.Fitness;
with Chess.Game;
with Chess.Search;
use type Chess.Game.Status_Kind;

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

   function Result return Integer_32 is
     (Chess.Game.Result_Kind'Pos (Chess.Game.Result_Of (G.Status)));

   function Can_Claim return Integer_32 is
     (if Chess.Game.Can_Claim (G) then 1 else 0);

   procedure Claim is
   begin
      Chess.Game.Claim_Draw (G);
   end Claim;

   function Pending_Promotion return Integer_32 is (Integer_32 (G.Promo_To));

   function Promote (Choice : Integer_32) return Integer_32 is
      Changed : Boolean := False;
   begin
      if Choice in 1 .. 4 then
         Chess.Game.Promote
           (G, (case Choice is when 1 => Queen, when 2 => Rook,
                               when 3 => Bishop, when others => Knight), Changed);
      end if;
      return (if Changed then 1 else 0);
   end Promote;

   function Side_Of (Side : Integer_32) return Color is
     (if Side = 0 then White else Black);

   function Term_Count return Integer_32 is (Term'Pos (Term'Last) + 1);

   function Valid_Term (T : Integer_32) return Boolean is
     (T in 0 .. Term_Count - 1);

   function Weight (Side : Integer_32; T : Integer_32) return Integer_32 is
     (if Valid_Term (T) then Integer_32 (G.W (Side_Of (Side)) (Term'Val (T))) else 0);

   function Weights_Hash_Hi (Side : Integer_32) return Unsigned_32 is
     (Unsigned_32 (Shift_Right (Hash (G.W (Side_Of (Side))), 32)));

   function Weights_Hash_Lo (Side : Integer_32) return Unsigned_32 is
     (Unsigned_32 (Hash (G.W (Side_Of (Side))) and 16#FFFF_FFFF#));

   function Valid_Ply (N : Integer_32) return Boolean is
     (N >= 1 and then N <= Integer_32 (G.Plies));

   function Ply_Think (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).Think_Ms) else 0);

   function Ply_Auto (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) and then G.Infos (Positive (N)).Auto then 1 else 0);

   function Ply_Legal (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).N_Legal) else 0);

   function Ply_Score (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).Score) else 0);

   function Ply_Term (N : Integer_32; T : Integer_32) return Integer_32 is
     (if Valid_Ply (N) and then Valid_Term (T)
      then Integer_32 (G.Infos (Positive (N)).Values (Term'Val (T))) else 0);

   function Ply_Cands (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).N_Cands) else 0);

   function Valid_Cand (N, K : Integer_32) return Boolean is
     (Valid_Ply (N) and then K >= 1 and then K <= Integer_32 (G.Infos (Positive (N)).N_Cands));

   function Ply_Cand_SAN (N : Integer_32; K : Integer_32) return Integer_32 is
   begin
      if not Valid_Cand (N, K) then
         return 0;
      end if;
      declare
         S : constant Chess.Notation.SAN_Text :=
           G.Infos (Positive (N)).Cands (Positive (K)).SAN;
      begin
         for J in 1 .. S.Len loop
            Text (J) := S.Data (J);
         end loop;
         return Integer_32 (S.Len);
      end;
   end Ply_Cand_SAN;

   function Put_Text (S : Chess.Notation.SAN_Text) return Integer_32 is
   begin
      for J in 1 .. S.Len loop
         Text (J) := S.Data (J);
      end loop;
      return Integer_32 (S.Len);
   end Put_Text;

   function Ply_Cand_Reply (N : Integer_32; K : Integer_32) return Integer_32 is
     (if Valid_Cand (N, K) then Put_Text (G.Infos (Positive (N)).Cands (Positive (K)).Reply) else 0);

   function Ply_Depth (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).Depth) else 0);

   function Ply_Nodes (N : Integer_32) return Integer_32 is
     (if Valid_Ply (N) then Integer_32 (G.Infos (Positive (N)).Nodes) else 0);

   function Thinking return Boolean is
     (G.Search.Active and then G.Status = Chess.Game.Ongoing
      and then G.Auto (G.Current.Side));

   function Think_Active return Integer_32 is (if Thinking then 1 else 0);

   function Think_Depth return Integer_32 is
     (if Thinking then Integer_32 (G.Search.Best_Depth) else 0);

   function Think_Nodes return Integer_32 is
     (if Thinking then Integer_32 (G.Search.Nodes) else 0);

   --  Best root move of the last completed iteration, or 0.
   function Think_Index return Natural is
      R : Chess.Search.Ranked;
      N : Natural;
   begin
      if not Thinking or else G.Search.Best_Depth = 0 then
         return 0;
      end if;
      Chess.Search.Ranking (G.Search, R, N);
      return R (1);
   end Think_Index;

   function Think_Best return Integer_32 is
      I : constant Natural := Think_Index;
      T : Chess.Notation.SAN_Text;
   begin
      if I = 0 then
         return 0;
      end if;
      Chess.Notation.To_SAN (G.Current, G.Legal, G.Legal.Items (I), T);
      return Put_Text (T);
   end Think_Best;

   function Think_Reply return Integer_32 is
      I : constant Natural := Think_Index;
      T : Chess.Notation.SAN_Text;
      U : Chess.Movegen.Undo_Info;
      L : Chess.Movegen.Move_List;
   begin
      if I = 0 or else not G.Search.Best_Has_Reply (I) then
         return 0;
      end if;
      Chess.Movegen.Make_Move (G.Current, G.Legal.Items (I), U);
      Chess.Movegen.Generate_Legal (G.Current, L);
      Chess.Notation.To_SAN (G.Current, L, G.Search.Best_Replies (I), T);
      Chess.Movegen.Unmake_Move (G.Current, G.Legal.Items (I), U);
      return Put_Text (T);
   end Think_Reply;

   function Think_Score return Integer_32 is
      I : constant Natural := Think_Index;
   begin
      return (if I = 0 then 0 else Integer_32 (G.Search.Best_Scores (I)));
   end Think_Score;

   function Ply_Cand_Score (N : Integer_32; K : Integer_32) return Integer_32 is
     (if Valid_Cand (N, K) then Integer_32 (G.Infos (Positive (N)).Cands (Positive (K)).Score) else 0);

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


end Chess.API;
