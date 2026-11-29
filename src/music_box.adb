--  Музыкальная шкатулка на числах Бернулли.
--
--  Валик — это цикл, штифты — массив, вращение — итерация.
--  Программа пишет кадры 1920 × 1080 (RGB, 30 кадров в секунду)
--  в стандартный вывод; ffmpeg только упаковывает их в MP4.
--
--  Использование:  music_box [первый_кадр [число_кадров]]

with Ada.Command_Line;
with Box;
with Canvas;
with Listing;
with Type_Faces;
with Score;

procedure Music_Box is

   use Ada.Command_Line;

   Frames_Per_Second : constant := 30;
   Frames_Per_Step   : constant := 15;   --  полсекунды на шаг валика
   Revolution        : constant := Score.Degrees * Frames_Per_Step;

   pragma Assert (Frames_Per_Step = Natural (Float (Frames_Per_Second) * Box.Seconds_Per_Step));

   First : Natural := 0;
   Count : Natural := Revolution;
   Angle : Score.Degree;     --  угол валика: после 359 снова 0
   Phase : Natural;          --  кадр внутри шага

   use type Score.Degree;

begin
   Type_Faces.Load ("assets/glyphs.atlas");
   Listing.Verify ("src/score.ads", "src/score.adb");

   if Argument_Count >= 1 then
      First := Natural'Value (Argument (1));
   end if;
   if Argument_Count >= 2 then
      Count := Natural'Value (Argument (2));
   end if;

   Angle := Score.Degree ((First / Frames_Per_Step) mod Score.Degrees);
   Phase := First mod Frames_Per_Step;

   --  Один оборот валика. Угол — модульный тип: Angle + 1 после 359 даёт 0,
   --  и цикл замыкается без единой проверки.
   for Frame in 1 .. Count loop
      Box.Draw (Angle, Float (Phase) / Float (Frames_Per_Step));
      Canvas.Emit;
      Phase := Phase + 1;
      if Phase = Frames_Per_Step then
         Phase := 0;
         Angle := Angle + 1;
      end if;
   end loop;
end Music_Box;
