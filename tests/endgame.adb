--  Endgame test set (v0.8; v0.9 adds cases 11-12): per position the depth reached at a fixed node
--  budget, then a conversion run: the search plays both sides (best-ranked
--  move, default weights) for at most Max_Plies plies at Move_Nodes per
--  move, stopping at mate, stalemate, threefold repetition, the 50-move
--  rule or insufficient material.
--  Usage: endgame [move_nodes] [max_plies] [depth_nodes]
with Ada.Text_IO;      use Ada.Text_IO;
with Ada.Command_Line; use Ada.Command_Line;
with Interfaces;       use Interfaces;
with Chess.Types;      use Chess.Types;
with Chess.Board;      use Chess.Board;
with Chess.Movegen;    use Chess.Movegen;
with Chess.Fitness;    use Chess.Fitness;
with Chess.Rules;
with Chess.Notation; use Chess.Notation;
with Chess.Search;

procedure Endgame is
   type Search_Access is access Chess.Search.Search_State;
   type Keys_Access is access Chess.Search.Key_History;
   S     : constant Search_Access := new Chess.Search.Search_State;
   Keys  : constant Keys_Access := new Chess.Search.Key_History;
   Move_Nodes : constant Natural := (if Argument_Count >= 1 then Natural'Value (Argument (1)) else 50_000);
   Max_Plies  : constant Natural := (if Argument_Count >= 2 then Natural'Value (Argument (2)) else 200);
   Depth_Nodes : constant Natural := (if Argument_Count >= 3 then Natural'Value (Argument (3)) else 1_000_000);
   type Str is access constant String;
   type Case_Rec is record
      Name : Str;
      FEN  : Str;
      Goal : Character;     --  'W' White should win, 'D' drawn
   end record;
   Cases : constant array (1 .. 12) of Case_Rec :=
     [(new String'("KQ v K"), new String'("8/8/8/3k4/8/8/8/3QK3 w - - 0 1"), 'W'),
      (new String'("KR v K"), new String'("8/8/8/4k3/8/8/8/R3K3 w - - 0 1"), 'W'),
      (new String'("KP v K (king on 6th)"), new String'("4k3/8/4K3/4P3/8/8/8/8 w - - 0 1"), 'W'),
      (new String'("Lucena R+P v R"), new String'("1K1k4/1P6/8/8/8/8/r7/2R5 w - - 0 1"), 'W'),
      (new String'("R+3P v 3P"), new String'("6k1/5pp1/7p/8/8/8/5PPP/R5K1 w - - 0 1"), 'W'),
      (new String'("R+2P v N+2P"), new String'("8/5pk1/6p1/8/3n4/6P1/5PK1/3R4 w - - 0 1"), 'W'),
      (new String'("R v N (draw)"), new String'("8/8/8/3k4/8/4n3/8/R3K3 w - - 0 1"), 'D'),
      (new String'("KQ v K (2)"), new String'("k7/8/8/8/8/8/8/4K1Q1 w - - 0 1"), 'W'),
      (new String'("KR v K (2)"), new String'("8/8/3k4/8/8/8/8/4K2R w - - 0 1"), 'W'),
      (new String'("R+P v N"), new String'("8/8/4k3/8/2n5/8/4P3/3RK3 w - - 0 1"), 'W'),
      --  v0.9: the kinds Black failed to convert in Robert's games.
      (new String'("R+B+2P v R+P"), new String'("1r6/7p/5k2/8/8/5PP1/2B2K2/3R4 w - - 0 1"), 'W'),
      (new String'("Q v R+2P"), new String'("8/5pk1/6p1/8/8/8/r7/4Q1K1 w - - 0 1"), 'W')];
   Converted : Natural := 0;
   Verbose : constant Boolean := Argument_Count >= 5;
   Only : constant Natural := (if Argument_Count >= 4 then Natural'Value (Argument (4)) else 0);
begin
   for CI in Cases'Range loop
    if Only = 0 or else CI = Only then
    declare
     C : Case_Rec renames Cases (CI);
    begin
      declare
         P, Root : Position;
         St : FEN_Status;
         L  : Move_List;
         U  : Undo_Info;
         R  : Chess.Search.Ranked;
         N  : Natural;
         Plies : Natural := 0;
         D_Sum, D1 : Natural := 0;
         Result : Str := new String'("unfinished");
         Reps : Natural;
      begin
         Set_FEN (C.FEN.all, P, St);
         Root := P;
         Generate_Legal (P, L);
         Keys (0) := P.Key;
         Chess.Search.Start (S.all, P, L, Default_Weights, 0, Depth_Nodes);
         Chess.Search.Set_Limits (S.all, Depth_Nodes, 2 * Depth_Nodes, Natural'Last);
         while not S.Done loop
            Chess.Search.Step (S.all, Keys.all, 20_000);
         end loop;
         D1 := S.Best_Depth;
         P := Root;
         loop
            Generate_Legal (P, L);
            if L.Count = 0 then
               Result := new String'(if In_Check (P, P.Side)
                                     then (if P.Side = Black then "1-0 mate" else "0-1 mate")
                                     else "draw stalemate");
               exit;
            end if;
            Reps := 1;
            for K in 0 .. Plies - 1 loop
               if Keys (K) = P.Key then
                  Reps := Reps + 1;
               end if;
            end loop;
            if Reps >= 3 then
               Result := new String'("draw repetition");
               exit;
            elsif P.Halfmove >= 100 then
               Result := new String'("draw 50-move");
               exit;
            elsif Chess.Rules.Insufficient_Material (P) then
               Result := new String'("draw material");
               exit;
            elsif Plies >= Max_Plies then
               exit;
            end if;
            Chess.Search.Start (S.all, P, L, Default_Weights, Plies, Move_Nodes);
            Chess.Search.Set_Limits (S.all, Move_Nodes, 2 * Move_Nodes, Natural'Last);
            while not S.Done loop
               Chess.Search.Step (S.all, Keys.all, 20_000);
            end loop;
            Chess.Search.Ranking (S.all, R, N);
            D_Sum := D_Sum + S.Best_Depth;
            Make_Move (P, L.Items (R (1)), U);
            Plies := Plies + 1;
            Keys (Plies) := P.Key;
         end loop;
         if (C.Goal = 'W' and then Result.all = "1-0 mate") or else (C.Goal = 'D' and then Result.all (1 .. 4) = "draw") then
            Converted := Converted + 1;
         end if;
         Put_Line (C.Name.all & ": depth" & D1'Image & " at" & Depth_Nodes'Image & " nodes | play: "
                   & Result.all & " after" & Plies'Image & " plies, mean depth"
                   & Natural'Image (if Plies > 0 then D_Sum * 10 / Plies else 0) & "/10");
         if Verbose then
            P := Root;
            for K in 1 .. Plies loop
               Generate_Legal (P, L);
               for I in 1 .. L.Count loop
                  declare
                     U2 : Undo_Info;
                     T  : SAN_Text;
                  begin
                     Make_Move (P, L.Items (I), U2);
                     if P.Key = Keys (K) then
                        Unmake_Move (P, L.Items (I), U2);
                        To_SAN (P, L, L.Items (I), T);
                        Put (" " & T.Data (1 .. T.Len));
                        Make_Move (P, L.Items (I), U2);
                        exit;
                     end if;
                     Unmake_Move (P, L.Items (I), U2);
                  end;
               end loop;
            end loop;
            New_Line;
         end if;
      end;
    end;
    end if;
   end loop;
   Put_Line ("expected outcome reached:" & Converted'Image & " of" & Cases'Length'Image);
end Endgame;
