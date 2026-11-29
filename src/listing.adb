with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Fixed;
with Ada.Text_IO;

package body Listing is

   use Ada.Strings;

   function Line (N : Line_Number) return String is
     (case N is
         when 1  => "type Pitch is range 0 .. 19;",
         when 2  => "",
         when 3  => "for N in Bernoulli.Index loop",
         when 4  => "   if Is_Zero (N) then",
         when 5  => "      Rest (2);",
         when 6  => "   else",
         when 7  => "      Chord (Denominator_Digits (N), not High (N));",
         when 8  => "      for D of Numerator_Digits (N) loop",
         when 9  => "         Strike (To_Pitch (D, High (N)));",
         when 10 => "      end loop;",
         when 11 => "      Rest (1);",
         when 12 => "   end if;",
         when 13 => "end loop;");

   package Text_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);

   function Read (Path : String) return Text_Vectors.Vector is
      use Ada.Text_IO;
      F : File_Type;
      V : Text_Vectors.Vector;
   begin
      Open (F, In_File, Path);
      while not End_Of_File (F) loop
         V.Append (Fixed.Trim (Get_Line (F), Both));
      end loop;
      Close (F);
      return V;
   end Read;

   procedure Verify (Spec_Path, Body_Path : String) is
      Spec  : constant Text_Vectors.Vector := Read (Spec_Path);
      Bod   : constant Text_Vectors.Vector := Read (Body_Path);
      First : constant String := Fixed.Trim (Line (1), Both);
      Found : Boolean := False;
   begin
      for L of Spec loop
         Found := Found or else L = First;
      end loop;
      if not Found then
         raise Program_Error with "listing line 1 not in " & Spec_Path;
      end if;

      for Start in 1 .. Natural (Bod.Length) - (Count - Loop_Head) loop
         Found := True;
         for K in Loop_Head .. Count loop
            if Bod (Start + K - Loop_Head) /= Fixed.Trim (Line (K), Both) then
               Found := False;
               exit;
            end if;
         end loop;
         if Found then
            return;
         end if;
      end loop;
      raise Program_Error with "listing does not match " & Body_Path;
   end Verify;

end Listing;
