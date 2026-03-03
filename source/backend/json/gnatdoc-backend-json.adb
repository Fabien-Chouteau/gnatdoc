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

with Ada.Characters.Handling;
with Ada.Environment_Variables;

with GNAT.SHA256;

with GNATCOLL.VFS;

with Interfaces;

with VSS.JSON.Content_Handlers;
with VSS.JSON.Push_Writers;
with VSS.Strings.Conversions;

with GNATdoc.Comments.JSON_Helpers;
with GNATdoc.Entities;
with GNATdoc.Projects;
with Streams;

package body GNATdoc.Backend.JSON is

   use type GNATCOLL.VFS.Virtual_File;

   Schema_Version : constant VSS.Strings.Virtual_String := "1";

   Crate_Env_Var   : constant String := "GNATDOC_CRATE";
   Version_Env_Var : constant String := "GNATDOC_VERSION";

   --  -----------------------------------------------------------------------
   --  Internal helpers
   --  -----------------------------------------------------------------------

   subtype Writer_Type is VSS.JSON.Push_Writers.JSON_Simple_Push_Writer;

   function Unit_Stem
     (Qualified_Name : VSS.Strings.Virtual_String)
      return GNATCOLL.VFS.Filesystem_String;
   --  Convert an Ada qualified name to a filename stem.
   --  "Foo.Bar.Baz" -> "foo-bar-baz"

   function Entity_Id
     (Signature : GNATdoc.Entities.Entity_Signature)
      return VSS.Strings.Virtual_String;
   --  Return the first 16 hex characters of the SHA-256 of the signature.

   procedure Write_Location
     (Writer      : in out Writer_Type;
      Loc         : GNATdoc.Source_Location;
      Source_Root : GNATCOLL.VFS.Virtual_File);

   procedure Write_Named_Section_Array
     (Writer   : in out Writer_Type;
      Sections : GNATdoc.Comments.JSON_Helpers.Section_Info_Vectors.Vector);

   procedure Write_Documentation
     (Writer : in out Writer_Type;
      Doc    : GNATdoc.Comments.Structured_Comment);

   procedure Write_Entity_Ref
     (Writer : in out Writer_Type;
      Ref    : GNATdoc.Entities.Entity_Reference);

   procedure Write_Ref_Set
     (Writer : in out Writer_Type;
      Key    : VSS.Strings.Virtual_String;
      Set    : GNATdoc.Entities.Entity_Reference_Sets.Set);
   --  Emit "key": [ ...entity refs... ] omitting the key when Set is empty.

   procedure Write_Entity_Fields
     (Writer      : in out Writer_Type;
      Entity      : GNATdoc.Entities.Entity_Information;
      Kind        : VSS.Strings.Virtual_String;
      Source_Root : GNATCOLL.VFS.Virtual_File);
   --  Emit the common fields shared by every entity object.

   procedure Write_Type_Hierarchy
     (Writer : in out Writer_Type;
      Entity : GNATdoc.Entities.Entity_Information);
   --  Emit the type-hierarchy fields for tagged/interface types.

   procedure Write_Entity_Set
     (Writer      : in out Writer_Type;
      Key         : VSS.Strings.Virtual_String;
      Set         : GNATdoc.Entities.Entity_Information_Sets.Set;
      Kind        : VSS.Strings.Virtual_String;
      Source_Root : GNATCOLL.VFS.Virtual_File);
   --  Emit "key": [ ...entity objects with fixed Kind... ]
   --  Omits the key when Set is empty.

   procedure Write_Subprogram_Set
     (Writer      : in out Writer_Type;
      Key         : VSS.Strings.Virtual_String;
      Set         : GNATdoc.Entities.Entity_Information_Sets.Set;
      Source_Root : GNATCOLL.VFS.Virtual_File);
   --  Like Write_Entity_Set but derives Kind from each entity's Kind field
   --  (ada_function / ada_procedure).

   procedure Write_Tagged_Type_Set
     (Writer      : in out Writer_Type;
      Key         : VSS.Strings.Virtual_String;
      Set         : GNATdoc.Entities.Entity_Information_Sets.Set;
      Source_Root : GNATCOLL.VFS.Virtual_File);
   --  Like Write_Entity_Set but derives Kind from the entity Kind field
   --  (ada_tagged_type / ada_interface_type) and also writes type hierarchy.

   procedure Write_Unit
     (Writer      : in out Writer_Type;
      Entity      : GNATdoc.Entities.Entity_Information;
      Crate       : VSS.Strings.Virtual_String;
      Version     : VSS.Strings.Virtual_String;
      Source_Root : GNATCOLL.VFS.Virtual_File);
   --  Emit the full JSON object for a compilation unit (top-level package).

   ---------------
   -- Unit_Stem --
   ---------------

   function Unit_Stem
     (Qualified_Name : VSS.Strings.Virtual_String)
      return GNATCOLL.VFS.Filesystem_String
   is
      S : String :=
        Ada.Characters.Handling.To_Lower
          (VSS.Strings.Conversions.To_UTF_8_String (Qualified_Name));

   begin
      for I in S'Range loop
         if S (I) = '.' then
            S (I) := '-';
         end if;
      end loop;

      return GNATCOLL.VFS.Filesystem_String (S);
   end Unit_Stem;

   ---------------
   -- Entity_Id --
   ---------------

   function Entity_Id
     (Signature : GNATdoc.Entities.Entity_Signature)
      return VSS.Strings.Virtual_String
   is
      Full : constant String :=
        GNAT.SHA256.Digest
          (VSS.Strings.Conversions.To_UTF_8_String (Signature.Image));

   begin
      return VSS.Strings.Conversions.To_Virtual_String
               (Full (Full'First .. Full'First + 15));
   end Entity_Id;

   --------------------
   -- Write_Location --
   --------------------

   procedure Write_Location
     (Writer      : in out Writer_Type;
      Loc         : GNATdoc.Source_Location;
      Source_Root : GNATCOLL.VFS.Virtual_File)
   is
      File_Value : VSS.Strings.Virtual_String;

   begin
      if Source_Root /= GNATCOLL.VFS.No_File and then not Loc.File.Is_Empty
      then
         declare
            Abs_File : constant GNATCOLL.VFS.Virtual_File :=
              GNATCOLL.VFS.Create
                (GNATCOLL.VFS.Filesystem_String
                   (VSS.Strings.Conversions.To_UTF_8_String (Loc.File)));
            Rel      : constant GNATCOLL.VFS.Filesystem_String :=
              Abs_File.Relative_Path (Source_Root);

         begin
            File_Value :=
              VSS.Strings.Conversions.To_Virtual_String (String (Rel));
         end;

      else
         File_Value := Loc.File;
      end if;

      Writer.Start_Object;
      Writer.Key_Name ("file");
      Writer.String_Value (File_Value);
      Writer.Key_Name ("line");
      Writer.Integer_Value (Interfaces.Integer_64 (Loc.Line));
      Writer.Key_Name ("column");
      Writer.Integer_Value (Interfaces.Integer_64 (Loc.Column));
      Writer.End_Object;
   end Write_Location;

   --------------------------------
   -- Write_Named_Section_Array --
   --------------------------------

   procedure Write_Named_Section_Array
     (Writer   : in out Writer_Type;
      Sections : GNATdoc.Comments.JSON_Helpers.Section_Info_Vectors.Vector)
   is
   begin
      Writer.Start_Array;

      for S of Sections loop
         Writer.Start_Object;
         Writer.Key_Name ("name");
         Writer.String_Value (S.Name);
         Writer.Key_Name ("description");
         Writer.String_Value (S.Description);
         Writer.End_Object;
      end loop;

      Writer.End_Array;
   end Write_Named_Section_Array;

   -------------------------
   -- Write_Documentation --
   -------------------------

   procedure Write_Documentation
     (Writer : in out Writer_Type;
      Doc    : GNATdoc.Comments.Structured_Comment)
   is
      use GNATdoc.Comments.JSON_Helpers;

      Desc    : constant VSS.Strings.Virtual_String  := Get_Description (Doc);
      Returns : constant VSS.Strings.Virtual_String  := Get_Returns (Doc);
      Params  : constant Section_Info_Vectors.Vector :=
        Get_Named_Sections (Doc, GNATdoc.Comments.Parameter);
      Excepts : constant Section_Info_Vectors.Vector :=
        Get_Named_Sections (Doc, GNATdoc.Comments.Raised_Exception);
      Fields  : constant Section_Info_Vectors.Vector :=
        Get_Named_Sections (Doc, GNATdoc.Comments.Field);
      Formals : constant Section_Info_Vectors.Vector :=
        Get_Named_Sections (Doc, GNATdoc.Comments.Formal);
      Enums   : constant Section_Info_Vectors.Vector :=
        Get_Named_Sections (Doc, GNATdoc.Comments.Enumeration_Literal);

   begin
      Writer.Start_Object;

      if not Desc.Is_Empty then
         Writer.Key_Name ("description");
         Writer.String_Value (Desc);
      end if;

      if not Params.Is_Empty then
         Writer.Key_Name ("parameters");
         Write_Named_Section_Array (Writer, Params);
      end if;

      if not Returns.Is_Empty then
         Writer.Key_Name ("returns");
         Writer.String_Value (Returns);
      end if;

      if not Excepts.Is_Empty then
         Writer.Key_Name ("exceptions");
         Write_Named_Section_Array (Writer, Excepts);
      end if;

      if not Fields.Is_Empty then
         Writer.Key_Name ("fields");
         Write_Named_Section_Array (Writer, Fields);
      end if;

      if not Formals.Is_Empty then
         Writer.Key_Name ("formals");
         Write_Named_Section_Array (Writer, Formals);
      end if;

      if not Enums.Is_Empty then
         Writer.Key_Name ("enumeration_literals");
         Write_Named_Section_Array (Writer, Enums);
      end if;

      Writer.End_Object;
   end Write_Documentation;

   ----------------------
   -- Write_Entity_Ref --
   ----------------------

   procedure Write_Entity_Ref
     (Writer : in out Writer_Type;
      Ref    : GNATdoc.Entities.Entity_Reference)
   is
      use GNATdoc.Entities;

   begin
      Writer.Start_Object;
      Writer.Key_Name ("qualified_name");
      Writer.String_Value (Ref.Qualified_Name);
      Writer.Key_Name ("id");
      Writer.String_Value (Entity_Id (Ref.Signature));

      --  Derive the unit filename stem from the enclosing entity when
      --  resolvable via the global lookup map.

      if To_Entity.Contains (Ref.Signature) then
         declare
            E : constant Entity_Information_Access :=
              To_Entity (Ref.Signature);

         begin
            if To_Entity.Contains (E.Enclosing) then
               Writer.Key_Name ("unit");
               Writer.String_Value
                 (VSS.Strings.Conversions.To_Virtual_String
                    (String (Unit_Stem
                       (To_Entity (E.Enclosing).Qualified_Name))));

            elsif E.Enclosing.Image.Is_Empty then
               --  Top-level entity: the unit IS the entity itself.
               Writer.Key_Name ("unit");
               Writer.String_Value
                 (VSS.Strings.Conversions.To_Virtual_String
                    (String (Unit_Stem (E.Qualified_Name))));
            end if;
         end;
      end if;

      Writer.End_Object;
   end Write_Entity_Ref;

   -------------------
   -- Write_Ref_Set --
   -------------------

   procedure Write_Ref_Set
     (Writer : in out Writer_Type;
      Key    : VSS.Strings.Virtual_String;
      Set    : GNATdoc.Entities.Entity_Reference_Sets.Set)
   is
   begin
      if Set.Is_Empty then
         return;
      end if;

      Writer.Key_Name (Key);
      Writer.Start_Array;

      for Ref of Set loop
         Write_Entity_Ref (Writer, Ref);
      end loop;

      Writer.End_Array;
   end Write_Ref_Set;

   -------------------------
   -- Write_Entity_Fields --
   -------------------------

   procedure Write_Entity_Fields
     (Writer      : in out Writer_Type;
      Entity      : GNATdoc.Entities.Entity_Information;
      Kind        : VSS.Strings.Virtual_String;
      Source_Root : GNATCOLL.VFS.Virtual_File)
   is
      Code : constant VSS.Strings.Virtual_String :=
        GNATdoc.Comments.JSON_Helpers.Get_Code_Snippet
          (Entity.Documentation);

   begin
      Writer.Key_Name ("id");
      Writer.String_Value (Entity_Id (Entity.Signature));
      Writer.Key_Name ("name");
      Writer.String_Value (Entity.Name);
      Writer.Key_Name ("qualified_name");
      Writer.String_Value (Entity.Qualified_Name);
      Writer.Key_Name ("kind");
      Writer.String_Value (Kind);
      Writer.Key_Name ("location");
      Write_Location (Writer, Entity.Location, Source_Root);

      if not Code.Is_Empty then
         Writer.Key_Name ("code");
         Writer.String_Value (Code);
      end if;

      if Entity.Documentation.Has_Documentation then
         Writer.Key_Name ("documentation");
         Write_Documentation (Writer, Entity.Documentation);
      end if;
   end Write_Entity_Fields;

   --------------------------
   -- Write_Type_Hierarchy --
   --------------------------

   procedure Write_Type_Hierarchy
     (Writer : in out Writer_Type;
      Entity : GNATdoc.Entities.Entity_Information)
   is
      use GNATdoc.Entities;

   begin
      if not Is_Undefined (Entity.Parent_Type) then
         Writer.Key_Name ("parent_type");
         Write_Entity_Ref (Writer, Entity.Parent_Type);
      end if;

      Write_Ref_Set (Writer, "progenitor_types",  Entity.Progenitor_Types);
      Write_Ref_Set (Writer, "derived_types",      Entity.Derived_Types);
      Write_Ref_Set (Writer, "dispatching_declared",
                     Entity.Dispatching_Declared);
      Write_Ref_Set (Writer, "dispatching_overridden",
                     Entity.Dispatching_Overrided);
      Write_Ref_Set (Writer, "dispatching_inherited",
                     Entity.Dispatching_Inherited);
      Write_Ref_Set (Writer, "prefix_callable_declared",
                     Entity.Prefix_Callable_Declared);
      Write_Ref_Set (Writer, "prefix_callable_inherited",
                     Entity.Prefix_Callable_Inherited);
   end Write_Type_Hierarchy;

   ----------------------
   -- Write_Entity_Set --
   ----------------------

   procedure Write_Entity_Set
     (Writer      : in out Writer_Type;
      Key         : VSS.Strings.Virtual_String;
      Set         : GNATdoc.Entities.Entity_Information_Sets.Set;
      Kind        : VSS.Strings.Virtual_String;
      Source_Root : GNATCOLL.VFS.Virtual_File)
   is
   begin
      if Set.Is_Empty then
         return;
      end if;

      Writer.Key_Name (Key);
      Writer.Start_Array;

      for E of Set loop
         if not Is_Private_Entity (E) then
            Writer.Start_Object;
            Write_Entity_Fields (Writer, E.all, Kind, Source_Root);
            Writer.End_Object;
         end if;
      end loop;

      Writer.End_Array;
   end Write_Entity_Set;

   --------------------------
   -- Write_Subprogram_Set --
   --------------------------

   procedure Write_Subprogram_Set
     (Writer      : in out Writer_Type;
      Key         : VSS.Strings.Virtual_String;
      Set         : GNATdoc.Entities.Entity_Information_Sets.Set;
      Source_Root : GNATCOLL.VFS.Virtual_File)
   is
      use GNATdoc.Entities;

   begin
      if Set.Is_Empty then
         return;
      end if;

      Writer.Key_Name (Key);
      Writer.Start_Array;

      for E of Set loop
         if not Is_Private_Entity (E) then
            declare
               Kind : constant VSS.Strings.Virtual_String :=
                 (if E.Kind = Ada_Function
                  then "ada_function"
                  else "ada_procedure");

            begin
               Writer.Start_Object;
               Write_Entity_Fields (Writer, E.all, Kind, Source_Root);
               Writer.End_Object;
            end;
         end if;
      end loop;

      Writer.End_Array;
   end Write_Subprogram_Set;

   ---------------------------
   -- Write_Tagged_Type_Set --
   ---------------------------

   procedure Write_Tagged_Type_Set
     (Writer      : in out Writer_Type;
      Key         : VSS.Strings.Virtual_String;
      Set         : GNATdoc.Entities.Entity_Information_Sets.Set;
      Source_Root : GNATCOLL.VFS.Virtual_File)
   is
      use GNATdoc.Entities;

   begin
      if Set.Is_Empty then
         return;
      end if;

      Writer.Key_Name (Key);
      Writer.Start_Array;

      for E of Set loop
         if not Is_Private_Entity (E) then
            declare
               Kind : constant VSS.Strings.Virtual_String :=
                 (if E.Kind = Ada_Interface_Type
                  then "ada_interface_type"
                  else "ada_tagged_type");

            begin
               Writer.Start_Object;
               Write_Entity_Fields (Writer, E.all, Kind, Source_Root);
               Write_Type_Hierarchy (Writer, E.all);
               Writer.End_Object;
            end;
         end if;
      end loop;

      Writer.End_Array;
   end Write_Tagged_Type_Set;

   ----------------
   -- Write_Unit --
   ----------------

   procedure Write_Unit
     (Writer      : in out Writer_Type;
      Entity      : GNATdoc.Entities.Entity_Information;
      Crate       : VSS.Strings.Virtual_String;
      Version     : VSS.Strings.Virtual_String;
      Source_Root : GNATCOLL.VFS.Virtual_File)
   is
   begin
      Writer.Start_Document;
      Writer.Start_Object;

      Writer.Key_Name ("schema_version");
      Writer.String_Value (Schema_Version);
      Writer.Key_Name ("crate");
      Writer.String_Value (Crate);
      Writer.Key_Name ("version");
      Writer.String_Value (Version);

      Write_Entity_Fields (Writer, Entity, "ada_package", Source_Root);

      --  Member collections — empty ones are omitted by each Write_*_Set.

      Write_Entity_Set
        (Writer, "simple_types",    Entity.Simple_Types,
         "ada_simple_type",    Source_Root);
      Write_Entity_Set
        (Writer, "array_types",     Entity.Array_Types,
         "ada_array_type",     Source_Root);
      Write_Entity_Set
        (Writer, "record_types",    Entity.Record_Types,
         "ada_record_type",    Source_Root);
      Write_Tagged_Type_Set
        (Writer, "tagged_types",    Entity.Tagged_Types,    Source_Root);
      Write_Tagged_Type_Set
        (Writer, "interface_types", Entity.Interface_Types, Source_Root);
      Write_Entity_Set
        (Writer, "protected_types", Entity.Protected_Types,
         "ada_protected_type", Source_Root);
      Write_Entity_Set
        (Writer, "task_types",      Entity.Task_Types,
         "ada_task_type",      Source_Root);
      Write_Entity_Set
        (Writer, "access_types",    Entity.Access_Types,
         "ada_access_type",    Source_Root);
      Write_Entity_Set
        (Writer, "subtypes",        Entity.Subtypes,
         "ada_subtype",        Source_Root);
      Write_Entity_Set
        (Writer, "constants",       Entity.Constants,
         "ada_constant",       Source_Root);
      Write_Entity_Set
        (Writer, "variables",       Entity.Variables,
         "ada_variable",       Source_Root);
      Write_Entity_Set
        (Writer, "exceptions",      Entity.Exceptions,
         "ada_exception",      Source_Root);
      Write_Subprogram_Set
        (Writer, "subprograms",     Entity.Subprograms,     Source_Root);
      Write_Entity_Set
        (Writer, "entries",         Entity.Entries,
         "ada_entry",          Source_Root);
      Write_Entity_Set
        (Writer, "generic_instantiations",
         Entity.Generic_Instantiations,
         "ada_package_instantiation", Source_Root);
      Write_Entity_Set
        (Writer, "formals",         Entity.Formals,
         "ada_formal",         Source_Root);
      Write_Entity_Set
        (Writer, "packages",        Entity.Packages,
         "ada_package",        Source_Root);

      Writer.End_Object;
      Writer.End_Document;
   end Write_Unit;

   --  -----------------------------------------------------------------------
   --  Backend interface
   --  -----------------------------------------------------------------------

   ------------------------------
   -- Add_Command_Line_Options --
   ------------------------------

   overriding procedure Add_Command_Line_Options
     (Self   : JSON_Backend;
      Parser : in out VSS.Command_Line.Parsers.Command_Line_Parser'Class)
   is
      pragma Unreferenced (Self, Parser);
   begin
      null;  --  Crate and version are read from environment variables.
   end Add_Command_Line_Options;

   ----------------
   -- Initialize --
   ----------------

   overriding procedure Initialize (Self : in out JSON_Backend) is
   begin
      Abstract_Backend (Self).Initialize;
      Self.Source_Root := GNATdoc.Projects.Project_File_Directory;
   end Initialize;

   ----------------------------------
   -- Process_Command_Line_Options --
   ----------------------------------

   overriding procedure Process_Command_Line_Options
     (Self   : in out JSON_Backend;
      Parser : VSS.Command_Line.Parsers.Command_Line_Parser'Class)
   is
      pragma Unreferenced (Parser);

   begin
      if Ada.Environment_Variables.Exists (Crate_Env_Var) then
         Self.Crate :=
           VSS.Strings.Conversions.To_Virtual_String
             (Ada.Environment_Variables.Value (Crate_Env_Var));
      end if;

      if Ada.Environment_Variables.Exists (Version_Env_Var) then
         Self.Version :=
           VSS.Strings.Conversions.To_Virtual_String
             (Ada.Environment_Variables.Value (Version_Env_Var));
      end if;
   end Process_Command_Line_Options;

   --------------
   -- Generate --
   --------------

   overriding procedure Generate (Self : in out JSON_Backend) is
      use type GNATCOLL.VFS.Filesystem_String;

   begin
      for E of GNATdoc.Entities.Globals.Packages loop
         if not Is_Private_Entity (E) then
            declare
               Filename : constant GNATCOLL.VFS.Filesystem_String :=
                 Unit_Stem (E.Qualified_Name) & ".json";
               Output   : aliased Streams.Output_Text_Stream;
               Writer   : Writer_Type;

            begin
               Output.Open
                 (GNATCOLL.VFS.Create_From_Dir
                    (Self.Output_Root, Filename));
               Writer.Set_Stream (Output'Unchecked_Access);
               Write_Unit
                 (Writer, E.all, Self.Crate, Self.Version, Self.Source_Root);
               Output.Close;
            end;
         end if;
      end loop;
   end Generate;

end GNATdoc.Backend.JSON;
