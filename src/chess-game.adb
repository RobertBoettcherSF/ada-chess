with Chess.Random;

package body Chess.Game is

   procedure Refresh_Status (G : in out Game_State) is
   begin
      if G.Legal.Count = 0 then
         if In_Check (G.Current, G.Current.Side) then
            G.Status := (if G.Current.Side = White then Black_Mates else White_Mates);
         else
            G.Status := Stalemate;
         end if;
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

   procedure New_Game (G : out Game_State; Seed : Unsigned_64; Base_Ms : Clock_Ms) is
      Start : constant Position := Start_Position;
   begin
      G.Start := Start;
      G.Current := Start;
      G.View := Start;
      G.Plies := 0;
      G.View_Ply := 0;
      G.Moves := [others => (From => 0, To => 0, Kind => Quiet, Promo => Empty)];
      G.SANs := [others => (Data => [others => ' '], Len => 0)];
      G.Clock := [others => Base_Ms];
      G.Auto := [others => True];
      G.Running := False;
      G.Waited := 0;
      G.Rng := Seed;
      G.Seed := Seed;
      G.Status := Ongoing;
      G.Selected := -1;
      Generate_Legal (G.Current, G.Legal);
   end New_Game;

   ----------
   -- Play --
   ----------

   procedure Play (G : in out Game_State; Index : Positive) is
      M : constant Move := G.Legal.Items (Index);
      U : Undo_Info;
   begin
      G.Plies := G.Plies + 1;
      To_SAN (G.Current, G.Legal, M, G.SANs (G.Plies));
      G.Moves (G.Plies) := M;
      Make_Move (G.Current, M, U);
      Generate_Legal (G.Current, G.Legal);
      G.View := G.Current;
      G.View_Ply := G.Plies;
      G.Waited := 0;
      G.Selected := -1;
      Refresh_Status (G);
   end Play;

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
   end Set_Auto;

   ----------
   -- Tick --
   ----------

   procedure Tick (G : in out Game_State; Ms : Natural; Changed : out Boolean) is
      Side    : constant Color := G.Current.Side;
      Elapsed : constant Natural := Natural'Min (Ms, Max_Tick);
      Index   : Positive;
   begin
      Changed := False;
      if not G.Running or else G.Status /= Ongoing then
         return;
      end if;
      if G.Clock (Side) <= Elapsed then
         G.Clock (Side) := 0;
         G.Status := (if Side = White then White_Flag_Fall else Black_Flag_Fall);
         G.Running := False;
         Changed := True;
         return;
      end if;
      G.Clock (Side) := G.Clock (Side) - Elapsed;
      if G.Auto (Side) then
         G.Waited := Natural'Min (G.Waited + Elapsed, Max_Tick);
         if G.Waited >= Auto_Interval and then G.Plies < Max_Plies
           and then G.Legal.Count > 0
         then
            Chess.Random.Pick (G.Rng, G.Legal.Count, Index);
            Play (G, Index);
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
      if G.Selected >= 0 and then Is_Target (G, Sq) then
         declare
            From  : constant Square := Square (G.Selected);
            Promo : constant Piece :=
              (if Kind_Of (G.Current.Cells (From)) = Pawn and then Rank_Of (Sq) in 0 | 7
               then Make_Piece (Side, Queen) else Empty);
            Index : constant Move_Count := Find (G.Legal, From, Sq, Promo);
         begin
            if Index > 0 then
               Play (G, Index);
               if G.Status = Ongoing then
                  G.Running := True;
               end if;
               Changed := True;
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
      end if;
      Rebuild_View (G);
   end Navigate;

end Chess.Game;
