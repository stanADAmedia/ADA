--  Фрагмент программы, который показан на экране.
--  Verify сверяет его с настоящим исходным текстом: на экране — ровно тот
--  цикл, которым набит валик, а не иллюстрация.

package Listing is

   Count : constant := 13;
   subtype Line_Number is Positive range 1 .. Count;

   function Line (N : Line_Number) return String;

   --  Номера строк, на которые указывает шкатулка.
   Loop_Head    : constant Line_Number := 3;
   Rest_Zero    : constant Line_Number := 5;
   Chord_Line   : constant Line_Number := 7;
   Digits_Head  : constant Line_Number := 8;
   Strike_Line  : constant Line_Number := 9;
   Breath_Line  : constant Line_Number := 11;
   Loop_End     : constant Line_Number := 13;

   --  Raises Program_Error, если строки 3 .. 13 не найдены подряд в Body_Path,
   --  а строка 1 — в Spec_Path.
   procedure Verify (Spec_Path, Body_Path : String);

end Listing;
