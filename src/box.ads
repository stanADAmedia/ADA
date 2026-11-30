--  Шкатулка на экране. Четыре поля, разделённые волосяными линиями:
--  01 полёт, который задаёт размер, 02 программа на Аде,
--  03 гребёнка и валик, 04 число, которое звучит сейчас.

with Score;

package Box is

   Seconds_Per_Step : constant := 0.5;

   --  Angle — шаг валика (модульный угол), Fraction — доля шага, 0.0 .. 1.0.
   procedure Draw (Angle : Score.Degree; Fraction : Float);

   --  Первая минута: рассказ склейкой планов. Frame — 0 .. Intro_Frames - 1.
   Intro_Frames : constant := 1800;
   procedure Draw_Intro (Frame : Natural);

end Box;
