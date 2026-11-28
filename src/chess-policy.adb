package body Chess.Policy is

   function Think_Target_Ms (T : Think_Input) return Natural is
      C      : constant Natural := T.Clock_Ms;
      Avail  : constant Natural := (if C > Reserve_Ms then C - Reserve_Ms else 0);
      Own_Moves : constant Natural := T.Fullmove - 1;
      Left   : constant Positive :=
        Natural'Max (Natural'Max (Min_Moves_Left, Moves_To_Go - Natural'Min (Own_Moves, Moves_To_Go)),
                     Own_Moves * Long_Game_Pct / 100);
      Target : Natural := Avail / Left;
   begin
      if T.Debug then
         return Debug_Think_Ms;
      end if;
      if T.Critical or else (C > Endgame_Clock_Ms and then T.Endgame) then
         Target := Target * 2;          --  tactics, or a simplified endgame: think longer
      elsif T.Fullmove <= Opening_Moves then
         Target := Target / 2;          --  opening: shorter
      end if;
      if Avail >= Min_Think_Ms * Floor_Moves then
         Target := Natural'Max (Target, Min_Think_Ms);
      end if;
      return Natural'Min (Target, Think_Cap_Ms (C));
   end Think_Target_Ms;

end Chess.Policy;
