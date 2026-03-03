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

--  Child package of GNATdoc.Comments giving the JSON backend read access to
--  documentation sections.  Being a child package it has visibility into the
--  private part of GNATdoc.Comments.

with Ada.Containers.Vectors;

with VSS.Strings;

package GNATdoc.Comments.JSON_Helpers is

   --  A single named documentation entry (parameter, exception, field, …)

   type Section_Info is record
      Name        : VSS.Strings.Virtual_String;
      Description : VSS.Strings.Virtual_String;
   end record;

   package Section_Info_Vectors is
     new Ada.Containers.Vectors (Positive, Section_Info);

   function Get_Description
     (Self : Structured_Comment) return VSS.Strings.Virtual_String;
   --  Return the text of the Description section as a Markdown string
   --  (lines joined with LF).  Returns empty string when absent.

   function Get_Returns
     (Self : Structured_Comment) return VSS.Strings.Virtual_String;
   --  Return the text of the Returns section as a Markdown string.
   --  Returns empty string when absent.

   function Get_Named_Sections
     (Self : Structured_Comment;
      Kind : Section_Kind) return Section_Info_Vectors.Vector;
   --  Return all sections of the given Kind as (Name, Description) pairs.
   --  Kind should be one of: Parameter, Formal, Enumeration_Literal, Field,
   --  Raised_Exception.

   function Get_Code_Snippet
     (Self : Structured_Comment) return VSS.Strings.Virtual_String;
   --  Return the Ada code snippet (lines joined with LF).
   --  Returns empty string when absent.

end GNATdoc.Comments.JSON_Helpers;
