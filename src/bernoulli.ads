--  Числа Бернулли, вычисленные точно: числитель и знаменатель —
--  целые произвольной длины (Ada 2022, Big_Integers).

with Ada.Numerics.Big_Numbers.Big_Integers;

package Bernoulli is

   Last : constant := 49;
   type Index is range 0 .. Last;

   function Is_Zero     (N : Index) return Boolean;
   function Is_Negative (N : Index) return Boolean;

   --  Цифры модуля числителя и знаменателя, без знака.
   function Numerator_Digits   (N : Index) return String;
   function Denominator_Digits (N : Index) return String;

private

   use Ada.Numerics.Big_Numbers.Big_Integers;

   type Fraction is record
      Num : Big_Integer;
      Den : Big_Integer;
   end record;

end Bernoulli;
