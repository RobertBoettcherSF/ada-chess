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
      Refresh_Status (G);
   end Play_With;

   Human_Info : constant Ply_Info :=
     (Think_Ms => 0, Auto => False, N_Legal => 0, Score => 0, N_Cands => 0,
      Cands => [others => (SAN => (Data => [others => ' '], Len => 0), Score => 0)],
      Values => [others => 0]);

   procedure Play (G : in out Game_State; Index : Positive) is
   begin
      Play_With (G, Index, Human_Info);
   end Play;

   ------------
   -- Choose --
   ------------

   procedure Choose
     (G : in out Game_State; Index : out Positive; Info : out Ply_Info)
   is
      Us     : constant Color := G.Current.Side;
      Them   : constant Color := Opponent (Us);
      Scores : array (1 .. Max_Moves) of Integer := [others => 0];
      Mates  : array (1 .. Max_Moves) of Boolean := [others => False];
      Order  : array (1 .. Max_Cands) of Natural := [others => 0];
      Values : Term_Values;

      procedure Score_Move (I : Positive; Score : out Integer; V : out Term_Values; Is_Mate : out Boolean) is
         M       : constant Move := G.Legal.Items (I);
         Moved   : constant Piece_Kind := Kind_Of (G.Current.Cells (M.From));
         Capture : constant Boolean := G.Current.Cells (M.To) /= Empty or else M.Kind = En_Passant;
         U       : Undo_Info;
         Replies : Move_List;
         King_N  : Natural := 0;
         Reps    : Positive := 1;
         Ctx     : Move_Context;
      begin
         Make_Move (G.Current, M, U);
         Generate_Legal (G.Current, Replies);
         for J in 1 .. Replies.Count loop
            if Replies.Items (J).From = G.Current.Kings (Them) then
               King_N := King_N + 1;
            end if;
         end loop;
         --  Earlier occurrences of the new position since the last
         --  irreversible move (plies Plies + 1 - Halfmove .. Plies).
         for J in Integer'Max (0, G.Plies + 1 - G.Current.Halfmove) .. G.Plies loop
            if G.Keys (J) = G.Current.Key then
               Reps := Reps + 1;
            end if;
         end loop;
         Ctx := (Us => Us, Moved_Kind => Moved, Was_Capture => Capture,
                 Was_Promotion => M.Promo /= Empty,
                 Own_Move_No => U.Fullmove, Replies => Replies.Count,
                 King_Replies => King_N, Gives_Check => In_Check (G.Current, Them),
                 Repetitions => Reps);
         Is_Mate := Replies.Count = 0 and then Ctx.Gives_Check;
         Evaluate (G.Current, Ctx, G.W (Us), V, Score);
         Unmake_Move (G.Current, M, U);
      end Score_Move;

      Best      : Integer := Integer'First;
      Any_Mate  : Boolean := False;
      Ties      : Natural := 0;
      Pick      : Positive;
      Seen      : Natural := 0;
      Dummy     : Boolean;
   begin
      for I in 1 .. G.Legal.Count loop
         Score_Move (I, Scores (I), Values, Mates (I));
         Any_Mate := Any_Mate or else Mates (I);
      end loop;
      --  Mate in one is always played; otherwise the best score.
      for I in 1 .. G.Legal.Count loop
         if (not Any_Mate or else Mates (I)) and then Scores (I) > Best then
            Best := Scores (I);
         end if;
      end loop;
      for I in 1 .. G.Legal.Count loop
         if (not Any_Mate or else Mates (I)) and then Scores (I) = Best then
            Ties := Ties + 1;
         end if;
      end loop;
      Chess.Random.Pick (G.Rng, Positive'Max (Ties, 1), Pick);
      Index := 1;
      for I in 1 .. G.Legal.Count loop
         if (not Any_Mate or else Mates (I)) and then Scores (I) = Best then
            Seen := Seen + 1;
            if Seen = Pick then
               Index := I;
            end if;
         end if;
      end loop;
      --  Top candidates: the chosen move first, then the next best.
      Order (1) := Index;
      for K in 2 .. Max_Cands loop
         for I in 1 .. G.Legal.Count loop
            if (for all J in 1 .. K - 1 => Order (J) /= I)
              and then (Order (K) = 0 or else Scores (I) > Scores (Order (K)))
            then
               Order (K) := I;
            end if;
         end loop;
      end loop;
      Info := Human_Info;
      Info.Auto := True;
      Info.Score := Scores (Index);
      for K in 1 .. Max_Cands loop
         if Order (K) in 1 .. G.Legal.Count then
            Info.N_Cands := K;
            To_SAN (G.Current, G.Legal, G.Legal.Items (Order (K)), Info.Cands (K).SAN);
            Info.Cands (K).Score := Scores (Order (K));
         end if;
      end loop;
      declare
         S : Integer;
      begin
         Score_Move (Index, S, Info.Values, Dummy);
      end;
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
      G.Selected := -1;
      G.Promo_To := -1;
   end Set_Auto;

   ---------------
   -- Can_Claim --
   ---------------

   function Can_Claim (G : Game_State) return Boolean is
     (G.Status = Ongoing
      and then (G.Current.Halfmove >= 100 or else Repetitions (G) >= 3));

   procedure Claim_Draw (G : in out Game_State) is
   begin
      if Can_Claim (G) then
         G.Status := (if Repetitions (G) >= 3 then Draw_Threefold else Draw_Fifty);
         G.Running := False;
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
      if G.Auto (Side) then
         G.Waited := Natural'Min (G.Waited + Elapsed, Max_Tick);
         if G.Waited >= Auto_Interval then
            if Can_Claim (G) then
               Claim_Draw (G);
            elsif G.Plies < Max_Plies and then G.Legal.Count > 0 then
               Choose (G, Index, Info);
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

end Chess.Game;
