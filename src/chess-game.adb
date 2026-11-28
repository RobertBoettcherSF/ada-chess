with Chess.Random;
with Chess.Rules;

package body Chess.Game is

   function Repetitions (G : Game_State) return Positive is
      Count : Positive := 1;
      First : constant Natural :=
        (if G.Current.Halfmove >= G.Plies then 0 else G.Plies - G.Current.Halfmove);
   begin
      for J in First .. G.Plies - 1 loop
         if G.Keys (J) = G.Keys (G.Plies) then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end Repetitions;

   procedure Refresh_Status (G : in out Game_State) is
   begin
      if G.Legal.Count = 0 then
         if In_Check (G.Current, G.Current.Side) then
            G.Status := (if G.Current.Side = White then Black_Mates else White_Mates);
         else
            G.Status := Stalemate;
         end if;
      elsif Chess.Rules.Insufficient_Material (G.Current) then
         G.Status := Draw_Dead_Position;
      elsif Repetitions (G) >= 5 then
         G.Status := Draw_Fivefold;
      elsif G.Current.Halfmove >= 150 then
         G.Status := Draw_Seventy_Five;
      elsif G.Plies = Max_Plies then
         G.Status := Ply_Limit;
      end if;
      if G.Status /= Ongoing then
         G.Running := False;
      end if;
   end Refresh_Status;

   procedure Rebuild_View (G : in out Game_State) is
      U : Undo_Info;
   begin
      G.View := G.Start;
      for I in 1 .. G.View_Ply loop
         Make_Move (G.View, G.Moves (I), U);
      end loop;
   end Rebuild_View;

   --------------
   -- New_Game --
   --------------

   procedure New_Game (G : in out Game_State; Seed : Unsigned_64; Base_Ms : Clock_Ms) is
      Start : constant Position := Start_Position;
      R     : Unsigned_64 := Seed xor 16#5EED_0F_F17E55#;
   begin
      G.Start := Start;
      G.Current := Start;
      G.View := Start;
      G.Plies := 0;
      G.View_Ply := 0;
      G.Keys (0) := Start.Key;
      G.Clock := [others => Base_Ms];
      G.Turn_Clock := Base_Ms;
      G.Auto := [others => True];
      G.W := [others => Default_Weights];
      Jitter (G.W (White), R, Jitter_Percent);
      Jitter (G.W (Black), R, Jitter_Percent);
      G.Running := False;
      G.Waited := 0;
      G.Rng := Seed;
      G.Seed := Seed;
      G.Status := Ongoing;
      G.Selected := -1;
      G.Promo_To := -1;
      G.Search.Active := False;
      G.Search.Done := False;
      G.Search.Best_Depth := 0;
      G.Auto_Resign := True;
      G.Debug := False;
      G.End_Taken := False;
      G.Bad_Run := [others => 0];
      G.Last_Scores := [others => [others => 0]];
      G.Resign_N := 0;
      G.Resign_Scores := [others => 0];
      G.Resign_Auto := False;
      Generate_Legal (G.Current, G.Legal);
   end New_Game;

   ----------
   -- Play --
   ----------

   procedure Play_With (G : in out Game_State; Index : Positive; Info : Ply_Info)
     with Pre => Index <= G.Legal.Count and then G.Plies < Max_Plies
   is
      M    : constant Move := G.Legal.Items (Index);
      Side : constant Color := G.Current.Side;
      U    : Undo_Info;
   begin
      G.Plies := G.Plies + 1;
      To_SAN (G.Current, G.Legal, M, G.SANs (G.Plies));
      G.Moves (G.Plies) := M;
      G.Infos (G.Plies) := Info;
      G.Infos (G.Plies).Think_Ms :=
        (if G.Turn_Clock >= G.Clock (Side) then G.Turn_Clock - G.Clock (Side) else 0);
      G.Infos (G.Plies).N_Legal := G.Legal.Count;
      Make_Move (G.Current, M, U);
      G.Keys (G.Plies) := G.Current.Key;
      Generate_Legal (G.Current, G.Legal);
      G.View := G.Current;
      G.View_Ply := G.Plies;
      G.Waited := 0;
      G.Selected := -1;
      G.Promo_To := -1;
      G.Turn_Clock := G.Clock (G.Current.Side);
      G.Search.Active := False;
      Refresh_Status (G);
   end Play_With;

   No_SAN : constant SAN_Text := (Data => [others => ' '], Len => 0);
   Human_Info : constant Ply_Info :=
     (Think_Ms => 0, Auto => False, N_Legal => 0, Score => 0, Depth => 0, Nodes => 0,
      N_Cands => 0, Cands => [others => (SAN => No_SAN, Reply => No_SAN, Score => 0)],
      Values => [others => 0]);

   procedure Play (G : in out Game_State; Index : Positive) is
   begin
      G.Bad_Run (G.Current.Side) := 0;    --  a human move breaks an Auto run
      Play_With (G, Index, Human_Info);
   end Play;

   ------------
   -- Resign --
   ------------

   procedure Resign (G : in out Game_State; Side : Color; By_Auto : Boolean) is
   begin
      G.Status := (if Side = White then White_Resigns else Black_Resigns);
      G.Resign_Auto := By_Auto;
      if By_Auto then
         G.Resign_N := Resign_Moves;
         G.Resign_Scores := G.Last_Scores (Side);
      else
         G.Resign_N := 0;
         G.Resign_Scores := [others => 0];
      end if;
      G.Running := False;
      G.Search.Active := False;
      G.Selected := -1;
      G.Promo_To := -1;
      G.View := G.Current;
      G.View_Ply := G.Plies;
   end Resign;

   function Should_Resign (G : Game_State; Side : Color) return Boolean is
     (G.Bad_Run (Side) >= Resign_Moves
      and then Chess.Rules.Can_Mate (G.Current, Opponent (Side)));

   --  Records an Auto search score for Side's move about to be played.
   procedure Note_Score (G : in out Game_State; Side : Color; Score : Integer) is
      W : Score_Window renames G.Last_Scores (Side);
   begin
      W (1 .. Resign_Moves - 1) := W (2 .. Resign_Moves);
      W (Resign_Moves) := Score;
      G.Bad_Run (Side) :=
        (if Score <= Resign_Score then Natural'Min (G.Bad_Run (Side) + 1, Resign_Moves) else 0);
   end Note_Score;

   function Human_Resign_Side (G : Game_State) return Integer is
   begin
      if G.Status /= Ongoing or else (G.Auto (White) and then G.Auto (Black)) then
         return -1;
      elsif not G.Auto (White) and then not G.Auto (Black) then
         return Color'Pos (G.Current.Side);
      else
         return (if G.Auto (White) then Color'Pos (Black) else Color'Pos (White));
      end if;
   end Human_Resign_Side;

   procedure Resign_Human (G : in out Game_State) is
      C : constant Integer := Human_Resign_Side (G);
   begin
      if C >= 0 then
         Resign (G, Color'Val (C), By_Auto => False);
      end if;
   end Resign_Human;

   procedure Set_Auto_Resign (G : in out Game_State; On : Boolean) is
   begin
      G.Auto_Resign := On;
   end Set_Auto_Resign;

   procedure Set_Debug (G : in out Game_State; On : Boolean) is
   begin
      G.Debug := On;
   end Set_Debug;

   procedure Take_End (G : in out Game_State; Due : out Boolean) is
   begin
      Due := G.Status /= Ongoing and then not G.End_Taken;
      if Due then
         G.End_Taken := True;
      end if;
   end Take_End;

   ------------------
   -- Think_Budget --
   ------------------

   function Think_Cap_Ms (G : Game_State) return Natural is
     (Natural'Min (G.Clock (G.Current.Side) / 100 * Max_Think_Pct, Max_Target_Ms));

   function Think_Target_Ms (G : Game_State) return Natural is
      C      : constant Natural := G.Clock (G.Current.Side);
      Avail  : constant Natural := (if C > Reserve_Ms then C - Reserve_Ms else 0);
      Own_Moves : constant Natural := G.Current.Fullmove - 1;
      Left   : constant Positive :=
        Natural'Max (Natural'Max (Min_Moves_Left, Moves_To_Go - Natural'Min (Own_Moves, Moves_To_Go)),
                     Own_Moves * Long_Game_Pct / 100);
      Target : Natural := Avail / Left;
      Critical : constant Boolean :=
        In_Check (G.Current, G.Current.Side)
        or else (G.Plies > 0 and then G.Moves (G.Plies).Kind in Capture | En_Passant);
   begin
      if G.Debug then
         return Debug_Think_Ms;
      end if;
      if Critical
        or else (C > Endgame_Clock_Ms
                 and then Chess.Search.Non_Pawn_Material (G.Current) <= Chess.Search.Endgame_Material)
      then
         Target := Target * 2;          --  tactics, or a simplified endgame: think longer
      elsif G.Current.Fullmove <= 4 then
         Target := Target / 2;          --  opening: shorter
      end if;
      if Avail >= Min_Think_Ms * Floor_Moves then
         Target := Natural'Max (Target, Min_Think_Ms);
      end if;
      return Natural'Min (Target, Think_Cap_Ms (G));
   end Think_Target_Ms;

   function Think_Hard_Ms (G : Game_State) return Natural is
     (if G.Debug then Debug_Think_Ms
      else Natural'Min (Think_Target_Ms (G) * 3 / 2, Think_Cap_Ms (G)));

   function Pace_Ms (G : Game_State) return Natural is
      C : constant Natural := G.Clock (G.Current.Side);
      P : constant Natural := (if C > Reserve_Ms then Auto_Interval else Natural'Max (50, C / 40));
   begin
      return (if G.Debug then Natural'Min (P, Debug_Think_Ms) else P);
   end Pace_Ms;

   function Think_Budget (G : Game_State) return Natural is
      Target : constant Natural := Think_Target_Ms (G);
   begin
      if G.Fixed_Nodes > 0 then
         --  Fixed-nodes mode (seeded replays): the clock only matters
         --  inside the reserve, where the search stops at depth 2.
         return (if Target = 0 then 0 else G.Fixed_Nodes);
      end if;
      return Target * Chess.Search.Nodes_Per_Ms;
   end Think_Budget;

   procedure Start_Think (G : in out Game_State) is
   begin
      Chess.Search.Start (G.Search, G.Current, G.Legal, G.W (G.Current.Side),
                          G.Plies, Think_Budget (G));
   end Start_Think;

   --  Picks the move from a finished search and fills Info.
   procedure Finish_Think
     (G : in out Game_State; Index : out Positive; Info : out Ply_Info)
   is
      Us    : constant Color := G.Current.Side;
      Them  : constant Color := Opponent (Us);
      R     : Chess.Search.Ranked;
      N     : Move_Count;
      Ties  : Positive := 1;
      Pick  : Positive;
      K     : Natural := 1;

      function Score_Of (I : Positive) return Integer is (G.Search.Best_Scores (I));

      procedure Reply_SAN (I : Positive; T : out SAN_Text) is
         U : Undo_Info;
         L : Move_List;
      begin
         T := No_SAN;
         if G.Search.Best_Has_Reply (I) then
            Make_Move (G.Current, G.Legal.Items (I), U);
            Generate_Legal (G.Current, L);
            To_SAN (G.Current, L, G.Search.Best_Replies (I), T);
            Unmake_Move (G.Current, G.Legal.Items (I), U);
         end if;
      end Reply_SAN;

      --  Term breakdown of the position right after the chosen move.
      procedure Values_Of (I : Positive; V : out Term_Values) is
         M       : constant Move := G.Legal.Items (I);
         Moved   : constant Piece_Kind := Kind_Of (G.Current.Cells (M.From));
         Took    : constant Boolean := M.Kind in Capture | En_Passant;
         U       : Undo_Info;
         Replies : Move_List;
         King_N  : Natural := 0;
         Reps    : Positive := 1;
         Sc      : Integer;
      begin
         Make_Move (G.Current, M, U);
         Generate_Legal (G.Current, Replies);
         for J in 1 .. Replies.Count loop
            if Replies.Items (J).From = G.Current.Kings (Them) then
               King_N := King_N + 1;
            end if;
         end loop;
         for J in Integer'Max (0, G.Plies + 1 - G.Current.Halfmove) .. G.Plies loop
            if G.Keys (J) = G.Current.Key then
               Reps := Reps + 1;
            end if;
         end loop;
         Evaluate (G.Current,
                   (Us => Us, Moved_Kind => Moved, Was_Capture => Took,
                    Was_Promotion => M.Promo /= Empty, Own_Move_No => U.Fullmove,
                    Replies => Replies.Count, King_Replies => King_N,
                    Gives_Check => In_Check (G.Current, Them), Repetitions => Reps),
                   G.W (Us), V, Sc);
         Unmake_Move (G.Current, M, U);
      end Values_Of;
   begin
      Chess.Search.Ranking (G.Search, R, N);
      while Ties < N and then Score_Of (R (Ties + 1)) = Score_Of (R (1)) loop
         Ties := Ties + 1;
      end loop;
      Chess.Random.Pick (G.Rng, Ties, Pick);
      Index := R (Pick);
      Info := Human_Info;
      Info.Auto := True;
      Info.Score := Score_Of (Index);
      Info.Depth := G.Search.Best_Depth;
      Info.Nodes := G.Search.Nodes;
      --  Candidates: the chosen move, then the rest of the ranking.
      Info.Cands (1).SAN := No_SAN;
      To_SAN (G.Current, G.Legal, G.Legal.Items (Index), Info.Cands (1).SAN);
      Reply_SAN (Index, Info.Cands (1).Reply);
      Info.Cands (1).Score := Info.Score;
      Info.N_Cands := 1;
      while Info.N_Cands < Max_Cands and then K <= N loop
         if R (K) /= Index then
            Info.N_Cands := Info.N_Cands + 1;
            To_SAN (G.Current, G.Legal, G.Legal.Items (R (K)), Info.Cands (Info.N_Cands).SAN);
            Reply_SAN (R (K), Info.Cands (Info.N_Cands).Reply);
            Info.Cands (Info.N_Cands).Score := Score_Of (R (K));
         end if;
         K := K + 1;
      end loop;
      Values_Of (Index, Info.Values);
      G.Search.Active := False;
   end Finish_Think;

   ------------
   -- Choose --
   ------------

   procedure Choose
     (G : in out Game_State; Index : out Positive; Info : out Ply_Info) is
   begin
      Start_Think (G);
      while not G.Search.Done loop
         Chess.Search.Step (G.Search, G.Keys, Natural'Last / 4);
      end loop;
      Finish_Think (G, Index, Info);
   end Choose;

   ----------------
   -- Toggle_Run --
   ----------------

   procedure Toggle_Run (G : in out Game_State) is
   begin
      if G.Running then
         G.Running := False;
      elsif G.Status = Ongoing then
         G.View_Ply := G.Plies;
         G.View := G.Current;
         G.Running := True;
         G.Waited := 0;
      end if;
   end Toggle_Run;

   procedure Set_Auto (G : in out Game_State; C : Color; On : Boolean) is
   begin
      G.Auto (C) := On;
      G.Search.Active := False;
      G.Selected := -1;
      G.Promo_To := -1;
   end Set_Auto;

   ---------------
   -- Can_Claim --
   ---------------

   function Can_Claim (G : Game_State) return Boolean is
     (G.Status = Ongoing
      and then (G.Current.Halfmove >= 100 or else Repetitions (G) >= 3));

   function Auto_Claims (G : Game_State) return Boolean is
     (Can_Claim (G)
      and then Chess.Search.Material_Lead (G.Current, G.Current.Side) < Chess.Search.Ahead_Margin);

   procedure Claim_Draw (G : in out Game_State) is
   begin
      if Can_Claim (G) then
         G.Status := (if Repetitions (G) >= 3 then Draw_Threefold else Draw_Fifty);
         G.Running := False;
         G.Search.Active := False;
         G.Selected := -1;
         G.Promo_To := -1;
      end if;
   end Claim_Draw;

   ----------
   -- Tick --
   ----------

   procedure Tick (G : in out Game_State; Ms : Natural; Changed : out Boolean) is
      Side    : constant Color := G.Current.Side;
      Elapsed : constant Natural := Natural'Min (Ms, Max_Tick);
      Index   : Positive;
      Info    : Ply_Info;
   begin
      Changed := False;
      if not G.Running or else G.Status /= Ongoing then
         return;
      end if;
      if G.Clock (Side) <= Elapsed then
         G.Clock (Side) := 0;
         if Chess.Rules.Can_Mate (G.Current, Opponent (Side)) then
            G.Status := (if Side = White then White_Flag_Fall else Black_Flag_Fall);
         else
            G.Status := Draw_Flag_No_Mate;
         end if;
         G.Running := False;
         Changed := True;
         return;
      end if;
      G.Clock (Side) := G.Clock (Side) - Elapsed;
      if G.Auto (Side) and then G.Plies < Max_Plies and then G.Legal.Count > 0 then
         G.Waited := Natural'Min (G.Waited + Elapsed, Max_Tick);
         if Auto_Claims (G) then
            if G.Waited >= Pace_Ms (G) then
               Claim_Draw (G);
               Changed := True;
            end if;
            return;
         end if;
         if not G.Search.Active then
            Start_Think (G);
         end if;
         if G.External and then not G.Search.Done then
            --  The host's worker searches; its result arrives through
            --  Chess.API. Emergency only: answer at depth 2 ourselves.
            if G.Clock (Side) < Reserve_Ms / 2 then
               Chess.Search.Start (G.Search, G.Current, G.Legal, G.W (Side), G.Plies, 0);
               while not G.Search.Done loop
                  Chess.Search.Step (G.Search, G.Keys, Natural'Last / 4);
               end loop;
            end if;
         elsif not G.Search.Done then
            --  About 80 % of a tick's time worth of nodes (at most 50 ms
            --  worth, so a slow host cannot snowball into longer ticks).
            Chess.Search.Step (G.Search, G.Keys,
                               Natural'Max (1, Natural'Min (Elapsed, 50) * Chess.Search.Nodes_Per_Ms * 4 / 5));
            --  Emergency only: never let a think run into the reserve.
            if not G.Search.Done and then G.Clock (Side) < Reserve_Ms / 2
              and then G.Search.Best_Depth >= 2
            then
               Chess.Search.Stop (G.Search);
            end if;
            Changed := True;     --  the engine panel shows the think
         end if;
         if G.Search.Done and then G.Waited >= Pace_Ms (G) then
            Finish_Think (G, Index, Info);
            Note_Score (G, Side, Info.Score);
            if G.Auto_Resign and then Should_Resign (G, Side) then
               Resign (G, Side, By_Auto => True);    --  instead of the move
            else
               Play_With (G, Index, Info);
            end if;
            Changed := True;
         end if;
      end if;
   end Tick;

   -----------
   -- Click --
   -----------

   function Is_Target (G : Game_State; Sq : Square) return Boolean is
   begin
      if G.Selected < 0 then
         return False;
      end if;
      for I in 1 .. G.Legal.Count loop
         if G.Legal.Items (I).From = Square (G.Selected)
           and then G.Legal.Items (I).To = Sq
         then
            return True;
         end if;
      end loop;
      return False;
   end Is_Target;

   procedure Human_Move (G : in out Game_State; Index : Positive; Changed : out Boolean) is
   begin
      Play_With (G, Index, Human_Info);
      if G.Status = Ongoing then
         G.Running := True;
      end if;
      Changed := True;
   end Human_Move;

   procedure Click (G : in out Game_State; Sq : Square; Changed : out Boolean) is
      Side : constant Color := G.Current.Side;

      function Has_Moves_From (S : Square) return Boolean is
      begin
         for I in 1 .. G.Legal.Count loop
            if G.Legal.Items (I).From = S then
               return True;
            end if;
         end loop;
         return False;
      end Has_Moves_From;
   begin
      Changed := False;
      if G.Status /= Ongoing or else G.Auto (Side) or else G.View_Ply /= G.Plies
        or else G.Plies = Max_Plies
      then
         return;
      end if;
      G.Promo_To := -1;
      if G.Selected >= 0 and then Is_Target (G, Sq) then
         declare
            From  : constant Square := Square (G.Selected);
            Index : constant Move_Count := Find (G.Legal, From, Sq, Empty);
         begin
            if Kind_Of (G.Current.Cells (From)) = Pawn and then Rank_Of (Sq) in 0 | 7 then
               G.Promo_To := Integer (Sq);     --  wait for the promotion choice
               Changed := True;
               return;
            elsif Index > 0 then
               Human_Move (G, Index, Changed);
               return;
            end if;
         end;
      end if;
      if Has_Moves_From (Sq) and then G.Selected /= Integer (Sq) then
         G.Selected := Integer (Sq);
      else
         G.Selected := -1;
      end if;
      Changed := True;
   end Click;

   procedure Promote (G : in out Game_State; Kind : Piece_Kind; Changed : out Boolean) is
      Index : Move_Count;
   begin
      Changed := False;
      if G.Promo_To < 0 or else G.Selected < 0 or else G.Status /= Ongoing
        or else Kind not in Knight .. Queen or else G.Plies = Max_Plies
      then
         return;
      end if;
      Index := Find (G.Legal, Square (G.Selected), Square (G.Promo_To),
                     Make_Piece (G.Current.Side, Kind));
      if Index > 0 then
         Human_Move (G, Index, Changed);
      end if;
   end Promote;

   --------------
   -- Navigate --
   --------------

   procedure Navigate (G : in out Game_State; Cmd : Nav_Command) is
   begin
      case Cmd is
         when To_Start => G.View_Ply := 0;
         when Back     => G.View_Ply := (if G.View_Ply > 0 then G.View_Ply - 1 else 0);
         when Forward  => G.View_Ply := Natural'Min (G.View_Ply + 1, G.Plies);
         when To_End   => G.View_Ply := G.Plies;
      end case;
      if G.View_Ply < G.Plies then
         G.Running := False;
         G.Selected := -1;
         G.Promo_To := -1;
      end if;
      Rebuild_View (G);
   end Navigate;

   procedure Navigate_To (G : in out Game_State; Ply : Natural) is
   begin
      G.View_Ply := Natural'Min (Ply, G.Plies);
      if G.View_Ply < G.Plies then
         G.Running := False;
         G.Selected := -1;
         G.Promo_To := -1;
      end if;
      Rebuild_View (G);
   end Navigate_To;

end Chess.Game;
