--  Станок Ады Лавлейс: вторая работа на тех же данных, что и шкатулка.
--  Кадры 1920 × 1080, 30 в секунду, в стандартный вывод сырыми RGB.
--
--  Использование:  weave [первый_кадр [число_кадров]]

with Ada.Command_Line;
with Canvas;
with Loom;
with Map;
with Type_Faces;

procedure Weave is
   use Ada.Command_Line;
   First : Natural := 0;
   Count : Natural := Loom.Total_Frames;
begin
   Type_Faces.Load ("assets/glyphs.atlas");
   Map.Load ("assets/map.bin");
   Loom.Prepare ("assets/elev.bin");
   --  weave shot S F ZOOM X Y FULL — один чистый кадр для публикаций;
   --  weave cloth — готовое полотно; weave cover — обложка.
   if Argument_Count >= 1 and then Argument (1) = "shot" then
      Loom.Draw_Still (Natural'Value (Argument (2)), Float'Value (Argument (3)),
                       Float'Value (Argument (4)), Float'Value (Argument (5)),
                       Float'Value (Argument (6)), Argument (7) = "1");
      Canvas.Emit;
      return;
   elsif Argument_Count >= 1 and then Argument (1) = "cloth" then
      Loom.Draw_Finished_Cloth
        (if Argument_Count >= 2 then Float'Value (Argument (2)) else 2.9);
      Canvas.Emit;
      return;
   elsif Argument_Count >= 1 and then Argument (1) = "cover" then
      Loom.Draw_Cover;
      Canvas.Emit;
      return;
   end if;
   if Argument_Count >= 1 then
      First := Natural'Value (Argument (1));
   end if;
   if Argument_Count >= 2 then
      Count := Natural'Value (Argument (2));
   end if;
   for Frame in First .. First + Count - 1 loop
      Loom.Draw (Frame mod Loom.Total_Frames);
      Canvas.Emit;
   end loop;
end Weave;
