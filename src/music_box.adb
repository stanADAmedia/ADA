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

begin
   Type_Faces.Load ("assets/glyphs.atlas");
   Listing.Verify ("src/score.ads", "src/score.adb");

   if Argument_Count >= 1 then
      First := Natural'Value (Argument (1));
   end if;
   if Argument_Count >= 2 then
      Count := Natural'Value (Argument (2));
   end if;

   --  Один оборот валика.
   for Frame in First .. First + Count - 1 loop
      Box.Draw (Float (Frame mod Revolution) / Float (Frames_Per_Step));
      Canvas.Emit;
   end loop;
end Music_Box;
