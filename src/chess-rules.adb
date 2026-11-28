package body Chess.Rules is

   type Counts is array (Color, Piece_Kind) of Natural;

   procedure Count (P : Position; N : out Counts; Light_B, Dark_B : out Natural) is
   begin
      N := [others => [others => 0]];
      Light_B := 0;
      Dark_B := 0;
      for S in Square loop
         if Is_On_Board (S) and then P.Cells (S) /= Empty then
            declare
               C : constant Color := Color_Of (P.Cells (S));
               K : constant Piece_Kind := Kind_Of (P.Cells (S));
            begin
               if N (C, K) < 64 then
                  N (C, K) := N (C, K) + 1;
               end if;
               if K = Bishop then
                  if (File_Of (S) + Rank_Of (S)) mod 2 = 1 then
                     Light_B := Light_B + 1;
                  else
                     Dark_B := Dark_B + 1;
                  end if;
               end if;
            end;
         end if;
      end loop;
   end Count;

   function Rest (N : Counts; C : Color; Except : Piece_Kind) return Natural is
      Total : Natural := 0;
   begin
      for K in Pawn .. Queen loop
         if K /= Except then
            Total := Total + N (C, K);
         end if;
      end loop;
      return Total;
   end Rest;

   function Insufficient_Material (P : Position) return Boolean is
      N : Counts;
      Light_B, Dark_B : Natural;
      Minors : Natural;
   begin
      Count (P, N, Light_B, Dark_B);
      if Rest (N, White, Bishop) + Rest (N, Black, Bishop) = 0
        and then (Light_B = 0 or else Dark_B = 0)
      then
         return True;   --  only kings and same-coloured bishops
      end if;
      Minors := N (White, Knight) + N (White, Bishop) + N (Black, Knight) + N (Black, Bishop);
      return Minors = 1
        and then Rest (N, White, Knight) - N (White, Bishop) = 0
        and then Rest (N, Black, Knight) - N (Black, Bishop) = 0;
   end Insufficient_Material;

   function Can_Mate (P : Position; C : Color) return Boolean is
      N : Counts;
      Light_B, Dark_B : Natural;
      Opp : constant Color := Opponent (C);
   begin
      if Insufficient_Material (P) then
         return False;
      end if;
      Count (P, N, Light_B, Dark_B);
      if Rest (N, C, King) = 0 then
         return False;   --  bare king
      end if;
      --  A lone minor cannot mate a bare king.
      return not (Rest (N, C, King) = 1
                  and then N (C, Knight) + N (C, Bishop) = 1
                  and then Rest (N, Opp, King) = 0);
   end Can_Mate;

   function Is_Dead (P : Position) return Boolean is
      Minors : array (Color) of Natural := [others => 0];
   begin
      if Insufficient_Material (P) then
         return True;
      end if;
      --  No pawn, rook or queen and at most one minor piece each.
      for Sq in Square loop
         if Is_On_Board (Sq) and then P.Cells (Sq) /= Empty then
            case Kind_Of (P.Cells (Sq)) is
               when Pawn | Rook | Queen => return False;
               when Knight | Bishop =>
                  Minors (Color_Of (P.Cells (Sq))) := Minors (Color_Of (P.Cells (Sq))) + 1;
                  if Minors (Color_Of (P.Cells (Sq))) > 1 then
                     return False;
                  end if;
               when King => null;
            end case;
         end if;
      end loop;
      return True;
   end Is_Dead;

end Chess.Rules;
