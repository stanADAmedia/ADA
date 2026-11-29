--  Партитура шкатулки: гребёнка, валик и штифты.

with Bernoulli;

package Score is

   --  Валик. Один оборот — триста шестьдесят шагов; угол — модульный тип,
   --  поэтому вращение замыкается само собой.
   Degrees : constant := 360;
   type Degree is mod Degrees;

   --  Высоты. Двадцать язычков гребёнки, и ни одного сверх того:
   --  нота вне диапазона — это Constraint_Error, а не фальшь.
   type Pitch is range 0 .. 19;
   subtype Low_Register  is Pitch range 0 .. 9;
   subtype High_Register is Pitch range 10 .. 19;

   --  Строй гребёнки, Гц. Длина язычка следует из частоты.
   function Frequency (P : Pitch) return Float;

   --  Регистр числа: положительные — наверху, отрицательные — внизу.
   function High (N : Bernoulli.Index) return Boolean is
     (not Bernoulli.Is_Negative (N));

   --  Цифра становится высотой.
   function To_Pitch (Digit : Character; High : Boolean) return Pitch;

   type Role is (Numerator, Denominator);

   --  Штифт: где он сидит на валике и какой язычок задевает.
   type Pin is record
      At_Degree : Degree;
      Note      : Pitch;
      Kind      : Role;
   end record;

   type Pin_Array is array (Positive range <>) of Pin;

   --  Все штифты валика.
   function Pins return Pin_Array;

   --  Фраза — одно число Бернулли. Первый шаг — аккорд из цифр знаменателя,
   --  дальше цифры числителя по одной, затем вдох.
   --  Нулевое число — два шага тишины.
   type Phrase is record
      Start  : Degree;
      Length : Positive;
   end record;

   function Phrase_Of (N : Bernoulli.Index) return Phrase;

   --  Пауза после последнего числа, до нового оборота.
   function Coda_Start return Degree;

end Score;
