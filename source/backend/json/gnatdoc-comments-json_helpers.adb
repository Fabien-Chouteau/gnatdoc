------------------------------------------------------------------------------
--                    GNAT Documentation Generation Tool                    --
--                                                                          --
--                     Copyright (C) 2025, AdaCore                         --
--                                                                          --
-- This is free software;  you can redistribute it  and/or modify it  under --
-- terms of the  GNU General Public License as published  by the Free Soft- --
-- ware  Foundation;  either version 3,  or (at your option) any later ver- --
-- sion.  This software is distributed in the hope  that it will be useful, --
-- but WITHOUT ANY WARRANTY;  without even the implied warranty of MERCHAN- --
-- TABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public --
-- License for  more details.  You should have  received  a copy of the GNU --
-- General  Public  License  distributed  with  this  software;   see  file --
-- COPYING3.  If not, go to http://www.gnu.org/licenses for a complete copy --
-- of the license.                                                          --
------------------------------------------------------------------------------

with VSS.Characters.Latin;
with VSS.String_Vectors;

package body GNATdoc.Comments.JSON_Helpers is

   use type VSS.Strings.Virtual_String;

   function Join_Lines
     (Text : VSS.String_Vectors.Virtual_String_Vector)
      return VSS.Strings.Virtual_String;

   ----------------
   -- Join_Lines --
   ----------------

   function Join_Lines
     (Text : VSS.String_Vectors.Virtual_String_Vector)
      return VSS.Strings.Virtual_String
   is
      Result : VSS.Strings.Virtual_String;
      First  : Boolean := True;

   begin
      for Line of Text loop
         if First then
            First := False;
         else
            Result.Append (VSS.Characters.Latin.Line_Feed);
         end if;

         Result.Append (Line);
      end loop;

      return Result;
   end Join_Lines;

   ---------------------
   -- Get_Description --
   ---------------------

   function Get_Description
     (Self : Structured_Comment) return VSS.Strings.Virtual_String is
   begin
      for Section of Self.Sections loop
         if Section.Kind = Description then
            return Join_Lines (Section.Text);
         end if;
      end loop;

      return VSS.Strings.Empty_Virtual_String;
   end Get_Description;

   -----------------
   -- Get_Returns --
   -----------------

   function Get_Returns
     (Self : Structured_Comment) return VSS.Strings.Virtual_String is
   begin
      for Section of Self.Sections loop
         if Section.Kind = Returns then
            return Join_Lines (Section.Text);
         end if;
      end loop;

      return VSS.Strings.Empty_Virtual_String;
   end Get_Returns;

   -------------------------
   -- Get_Named_Sections --
   -------------------------

   function Get_Named_Sections
     (Self : Structured_Comment;
      Kind : Section_Kind) return Section_Info_Vectors.Vector
   is
      Result : Section_Info_Vectors.Vector;

   begin
      for Section of Self.Sections loop
         if Section.Kind = Kind then
            Result.Append
              (Section_Info'
                 (Name        => Section.Name,
                  Description => Join_Lines (Section.Text)));
         end if;
      end loop;

      return Result;
   end Get_Named_Sections;

   ----------------------
   -- Get_Code_Snippet --
   ----------------------

   function Get_Code_Snippet
     (Self : Structured_Comment) return VSS.Strings.Virtual_String is
   begin
      for Section of Self.Sections loop
         if Section.Kind = Snippet and then Section.Symbol = "ada" then
            return Join_Lines (Section.Text);
         end if;
      end loop;

      return VSS.Strings.Empty_Virtual_String;
   end Get_Code_Snippet;

end GNATdoc.Comments.JSON_Helpers;
