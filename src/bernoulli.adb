with Ada.Strings.Fixed;

package body Bernoulli is

   Values : array (Index) of Fraction;

   function Reduce (N, D : Big_Integer) return Fraction is
      Num : Big_Integer := N;
      Den : Big_Integer := D;
      G   : Big_Integer;
   begin
      if Den < 0 then
         Num := -Num;
         Den := -Den;
      end if;
      if Num = 0 then
         return (Num => 0, Den => 1);
      end if;
      G := Greatest_Common_Divisor (Num, Den);
      return (Num => Num / G, Den => Den / G);
   end Reduce;

   function "+" (L, R : Fraction) return Fraction is
     (Reduce (L.Num * R.Den + R.Num * L.Den, L.Den * R.Den));

   function Digits_Of (X : Big_Integer) return String is
     (Ada.Strings.Fixed.Trim (To_String (abs X), Ada.Strings.Both));

   function Is_Zero (N : Index) return Boolean is (Values (N).Num = 0);
   function Is_Negative (N : Index) return Boolean is (Values (N).Num < 0);

   function Numerator_Digits (N : Index) return String is
     (Digits_Of (Values (N).Num));
   function Denominator_Digits (N : Index) return String is
     (Digits_Of (Values (N).Den));

   --  B(m) = -1/(m+1) * Σ C(m+1, k) B(k), k = 0 .. m-1
   procedure Compute is
      Sum : Fraction;
      C   : Big_Integer;
   begin
      Values (0) := (Num => 1, Den => 1);
      for M in 1 .. Last loop
         Sum := (Num => 0, Den => 1);
         C   := 1;
         for K in 0 .. M - 1 loop
            Sum := Sum + (Num => C * Values (Index (K)).Num,
                          Den => Values (Index (K)).Den);
            C := C * To_Big_Integer (M + 1 - K) / To_Big_Integer (K + 1);
         end loop;
         Values (Index (M)) := Reduce (-Sum.Num, Sum.Den * To_Big_Integer (M + 1));
      end loop;
   end Compute;

begin
   Compute;
end Bernoulli;
