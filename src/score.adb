with Ada.Numerics.Elementary_Functions;

package body Score is

   use Ada.Numerics.Elementary_Functions;
   use Bernoulli;

   --  Цифре 0 .. 9 соответствует ступень пентатоники в две октавы.
   Steps_Of_Digit : constant array (0 .. 9) of Natural :=
     [0, 2, 4, 7, 9, 12, 14, 16, 19, 21];

   function Frequency (P : Pitch) return Float is
      Semitone : constant Natural :=
        (if P in High_Register then 24 else 0)
        + Steps_Of_Digit (Natural (P) mod 10);
   begin
      return 220.0 * 2.0 ** (Float (Semitone) / 12.0);
   end Frequency;

   --  Если бы сумма вышла за пределы гребёнки, преобразование Pitch (...)
   --  подняло бы Constraint_Error.
   function To_Pitch (Digit : Character; High : Boolean) return Pitch is
      D : constant Natural := Character'Pos (Digit) - Character'Pos ('0');
   begin
      return Pitch ((if High then 10 else 0) + D);
   end To_Pitch;

   Max_Pins : constant := 1024;
   Table    : Pin_Array (1 .. Max_Pins);
   Count    : Natural := 0;
   Phrases  : array (Index) of Phrase;
   Coda     : Degree;
   Cursor   : Natural := 0;   --  текущий шаг валика при набивке

   function Pins return Pin_Array is (Table (1 .. Count));
   function Phrase_Of (N : Index) return Phrase is (Phrases (N));
   function Coda_Start return Degree is (Coda);

   procedure Put (Note : Pitch; Kind : Role) is
   begin
      for P of Table (1 .. Count) loop
         if P.At_Degree = Degree (Cursor) and then P.Note = Note then
            return;  --  на одном шаге один язычок задевают один раз
         end if;
      end loop;
      Count := Count + 1;
      Table (Count) := (Degree (Cursor), Note, Kind);
   end Put;

   --  Три команды набивки валика.

   procedure Rest (Steps : Positive) is
   begin
      Cursor := Cursor + Steps;
   end Rest;

   procedure Chord (Notes : String; High : Boolean) is
   begin
      if Notes /= "1" then
         for D of Notes loop
            Put (To_Pitch (D, High), Denominator);
         end loop;
      end if;
      Cursor := Cursor + 1;
   end Chord;

   procedure Strike (Note : Pitch) is
   begin
      Put (Note, Numerator);
      Cursor := Cursor + 1;
   end Strike;

   --  Разметка фраз: где на валике начинается каждое число.
   procedure Measure is
      Step   : Natural := 0;
      Length : Positive;
   begin
      for N in Index loop
         Length := (if Is_Zero (N) then 2 else Numerator_Digits (N)'Length + 2);
         Phrases (N) := (Start => Degree (Step), Length => Length);
         Step := Step + Length;
      end loop;
      pragma Assert (Step < Degrees, "valik is too short for the score");
      Coda := Degree (Step);
   end Measure;

begin
   Measure;

   --  Набивка валика. Этот цикл показан на экране.
   for N in Bernoulli.Index loop
      if Is_Zero (N) then
         Rest (2);
      else
         Chord (Denominator_Digits (N), not High (N));
         for D of Numerator_Digits (N) loop
            Strike (To_Pitch (D, High (N)));
         end loop;
         Rest (1);
      end if;
   end loop;

   pragma Assert (Degree (Cursor) = Coda);
end Score;
