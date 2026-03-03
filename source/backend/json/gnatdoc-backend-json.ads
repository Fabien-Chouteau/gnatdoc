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

private with GNATCOLL.VFS;

package GNATdoc.Backend.JSON is

   type JSON_Backend is new Abstract_Backend with private;

private

   type JSON_Backend is new Abstract_Backend with record
      Crate       : VSS.Strings.Virtual_String;  --  from GNATDOC_CRATE env var
      Version     : VSS.Strings.Virtual_String;  --  from GNATDOC_VERSION env var
      Source_Root : GNATCOLL.VFS.Virtual_File;   --  crate root directory
   end record;

   overriding procedure Initialize (Self : in out JSON_Backend);

   overriding procedure Generate (Self : in out JSON_Backend);

   overriding procedure Add_Command_Line_Options
     (Self   : JSON_Backend;
      Parser : in out VSS.Command_Line.Parsers.Command_Line_Parser'Class);

   overriding procedure Process_Command_Line_Options
     (Self   : in out JSON_Backend;
      Parser : VSS.Command_Line.Parsers.Command_Line_Parser'Class);

   overriding function Name
     (Self : in out JSON_Backend) return VSS.Strings.Virtual_String
      is ("json");

end GNATdoc.Backend.JSON;
