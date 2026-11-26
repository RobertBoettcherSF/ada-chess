package body Chess.Zobrist is

   function Mix (X : Unsigned_64) return Unsigned_64 is
      Z : Unsigned_64 := X + 16#9E37_79B9_7F4A_7C15#;
   begin
      Z := (Z xor Shift_Right (Z, 30)) * 16#BF58_476D_1CE4_E5B9#;
      Z := (Z xor Shift_Right (Z, 27)) * 16#94D0_49BB_1331_11EB#;
      return Z xor Shift_Right (Z, 31);
   end Mix;

end Chess.Zobrist;
