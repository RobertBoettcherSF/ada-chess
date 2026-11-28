package body Chess.Material is

   procedure Add (S : in out Summary; C : Color; K : Piece_Kind) is
   begin
      S.White_Lead := S.White_Lead + (if C = White then 1 else -1) * Piece_Value (K);
      if K not in Pawn | King then
         S.Non_Pawn (C) := S.Non_Pawn (C) + Piece_Value (K);
      end if;
      if K = Queen then
         S.Queens (C) := S.Queens (C) + 1;
      end if;
   end Add;

   function Summarise (P : Position) return Summary is
      S : Summary := Empty_Summary;
   begin
      for Sq in Square loop
         if Is_On_Board (Sq) and then P.Cells (Sq) /= Empty then
            Add (S, Color_Of (P.Cells (Sq)), Kind_Of (P.Cells (Sq)));
         end if;
      end loop;
      return S;
   end Summarise;

   function Is_Passed (P : Position; Sq : Square; C : Color) return Boolean is
      F    : constant File_Index := File_Of (Sq);
      Them : constant Piece := Make_Piece (Opponent (C), Pawn);
   begin
      for R in Rank_Index loop
         if (C = White and then R > Rank_Of (Sq)) or else (C = Black and then R < Rank_Of (Sq)) then
            for DF in -1 .. 1 loop
               if F + DF in File_Index and then P.Cells (Make_Square (F + DF, R)) = Them then
                  return False;
               end if;
            end loop;
         end if;
      end loop;
      return True;
   end Is_Passed;

end Chess.Material;
