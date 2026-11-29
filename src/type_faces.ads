--  Текст. Глифы берутся из атласа assets/glyphs.atlas
--  (растр шрифтов Inter и IBM Plex Mono), раскладку и вывод делает Ада.
--  Строки — UTF-8.

with Canvas;

package Type_Faces is

   type Face is (Title, Body_Text, Small, Display, Code, Meta);

   procedure Load (Path : String);

   --  Трекинг — добавка к ширине хода каждого знака, в пикселях.
   function Width (F : Face; S : String; Tracking : Float := 0.0) return Float;

   procedure Draw (F : Face; X, Baseline : Float; S : String;
                   C : Canvas.Color; Alpha : Float := 1.0;
                   Tracking : Float := 0.0);

   --  То же справа налево: X — правый край строки.
   procedure Draw_Right (F : Face; X, Baseline : Float; S : String;
                         C : Canvas.Color; Alpha : Float := 1.0;
                         Tracking : Float := 0.0);

   --  Один знак (код Unicode); возвращает ширину хода.
   procedure Draw_Char (F : Face; X, Baseline : Float; Code_Point : Natural;
                        C : Canvas.Color; Alpha : Float; Advance : out Float);

   --  Подстрочные цифры: 24 → «₂₄».
   function Subscript (N : Natural) return String;

end Type_Faces;
