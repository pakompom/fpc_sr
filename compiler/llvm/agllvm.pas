{
    Modified 2026-09-15 for this port: enable Android ARM64 LLVM output.

    Copyright (c) 1998-2013 by the Free Pascal team

    This unit implements the generic part of the LLVM IR writer

    This program is free software; you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation; either version 2 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program; if not, write to the Free Software
    Foundation, Inc., 675 Mass Ave, Cambridge, MA 02139, USA.

 ****************************************************************************
}
unit agllvm;

{$i fpcdefs.inc}

interface

    uses
      cclasses,
      globtype,globals,systems,
      aasmbase,aasmtai,aasmdata,symtype,
      assemble,
      aasmllvm, aasmllvmmetadata;

    type
      tmetadatakind = (
        mk_none,
        mk_normal,
        mk_specialised,
        mk_specialised_bool,
        mk_specialised_enum,
        mk_specialised_qword
      );

      TLLVMInstrWriter = class;

      TLLVMModuleInlineAssemblyDecorator = class(IExternalAssemblerOutputFileDecorator)
       function LineFilter(const s: AnsiString): AnsiString;
       function LinePrefix: AnsiString;
       function LinePostfix: AnsiString;
       function LineEnding(const deflineending: ShortString): ShortString;
      end;

      TLLVMFunctionInlineAssemblyDecorator = class(IExternalAssemblerOutputFileDecorator)
       function LineFilter(const s: AnsiString): AnsiString;
       function LinePrefix: AnsiString;
       function LinePostfix: AnsiString;
       function LineEnding(const deflineending: ShortString): ShortString;
      end;

      TLLVMAssember=class(texternalassembler)
      protected
        ffuncinlasmdecorator: TLLVMFunctionInlineAssemblyDecorator;
        fdecllevel: longint;
{$ifdef aarch64}
        ftargetfeatures: string;
{$endif}

        procedure WriteExtraHeader;virtual;
        procedure WriteExtraFooter;virtual;
        procedure WriteInstruction(hp: tai);
        procedure WriteLlvmInstruction(hp: tai);
        procedure WriteDirectiveName(dir: TAsmDirective); virtual;
        procedure WriteRealConst(hp: tai_realconst; do_line: boolean);
        procedure WriteOrdConst(hp: tai_const; inmetadatakind: tmetadatakind);
        procedure WriteTai(const replaceforbidden: boolean; const do_line: boolean; inmetadatakind: tmetadatakind; var InlineLevel: cardinal; var asmblock: boolean; var hp: tai);
       public
        constructor CreateWithWriter(info: pasminfo; wr: TExternalAssemblerOutputFile; freewriter, smart: boolean); override;
        procedure WriteTree(p:TAsmList);override;
        procedure WriteAsmList;override;
        procedure WriteFunctionInlineAsmList(list: tasmlist);
        destructor destroy; override;
       protected
        InstrWriter: TLLVMInstrWriter;
      end;

      TLLVMClangAssember=class(TLLVMAssember)
      public
       function MakeCmdLine: TCmdStr; override;
       function DoAssemble: boolean; override;
       function RerunAssembler: boolean; override;
      protected
       function DoPipe: boolean; override;
      private
       fnextpass: byte;
      end;


      {# This is the base class for writing instructions.

         The WriteInstruction() method must be overridden
         to write a single instruction to the assembler
         file.
      }
      TLLVMInstrWriter = class
        constructor create(_owner: TLLVMAssember);
        procedure WriteInstruction(hp : tai);
        procedure WriterInstructionMetadata(sep: TSymStr; metatai: tai);
       protected
        owner: TLLVMAssember;

        { Type names remain fixed while writing the module. }
        typenames: array[0..255] of record
          key: tdef;
          value: TSymStr;
        end;
        procedure writetype(def: tdef);
        procedure writeopcode(hp: taillvm);
        procedure writeoper(const o:toper; refwithalign: boolean);
        procedure writetaioper(ai: tai);
        procedure writeparas(const paras: tfplist; asmblock: boolean);
        procedure WriteAsmRegisterAllocationClobbers(list: tasmlist);
      end;


implementation

    uses
      SysUtils,
      cutils,cfileutl,
      fmodule,verbose,
      objcasm,
      aasmcnst,symconst,symdef,symtable,
{$ifdef wasm32}
      aasmcpu,
{$endif}
      llvmbase,itllvm,llvmdef,
      cgbase,cgutils,cpubase,cpuinfo,triplet,llvminfo;

    const
      line_length = 70;

    type
{$ifdef cpuextended}
      t80bitarray = array[0..9] of byte;
{$endif cpuextended}
      t64bitarray = array[0..7] of byte;
      t32bitarray = array[0..3] of byte;

{****************************************************************************}
{                          Support routines                                  }
{****************************************************************************}

    function single2str(d : single) : string;
      var
         hs : string;
      begin
         str(d,hs);
      { replace space with + }
         if hs[1]=' ' then
          hs[1]:='+';
         single2str:=hs
      end;

    function double2str(d : double) : string;
      var
         hs : string;
      begin
         str(d,hs);
      { replace space with + }
         if hs[1]=' ' then
          hs[1]:='+';
         double2str:=hs
      end;

    function extended2str(e : extended) : string;
      var
         hs : string;
      begin
         str(e,hs);
      { replace space with + }
         if hs[1]=' ' then
          hs[1]:='+';
         extended2str:=hs
      end;


{****************************************************************************}
{               Decorator for module-level inline assembly                   }
{****************************************************************************}

    function TLLVMModuleInlineAssemblyDecorator.LineFilter(const s: AnsiString): AnsiString;
      var
        i: longint;
      begin
        result:='';
        for i:=1 to length(s) do
          begin
            case s[i] of
              #0..#31,
              #127..#255,
              '"','\':
                result:=result+'\'+hexstr(ord(s[i]),2);
            else
              result:=result+s[i];
            end;
          end;
        end;


    function TLLVMModuleInlineAssemblyDecorator.LinePrefix: AnsiString;
      begin
        result:='module asm "';
      end;


    function TLLVMModuleInlineAssemblyDecorator.LinePostfix: AnsiString;
      begin
        result:='"';
      end;


    function TLLVMModuleInlineAssemblyDecorator.LineEnding(const deflineending: ShortString): ShortString;
      begin
        result:=deflineending
      end;


{****************************************************************************}
{              Decorator for function-level inline assembly                  }
{****************************************************************************}


    function TLLVMFunctionInlineAssemblyDecorator.LineFilter(const s: AnsiString): AnsiString;
      var
        i: longint;
      begin
        result:='';
        for i:=1 to length(s) do
          begin
            case s[i] of
              { escape dollars }
              '$':
                 result:=result+'$$';
              { ` is used as placeholder for a single dollar (reference to
                 argument to the inline assembly) }
              '`':
                 result:=result+'$';
              #0..#31,
              #127..#255,
              '"','\':
                result:=result+'\'+hexstr(ord(s[i]),2);
            else
              result:=result+s[i];
            end;
          end;
        end;


    function TLLVMFunctionInlineAssemblyDecorator.LinePrefix: AnsiString;
      begin
        result:='';
      end;


    function TLLVMFunctionInlineAssemblyDecorator.LinePostfix: AnsiString;
      begin
        result:='';
      end;


    function TLLVMFunctionInlineAssemblyDecorator.LineEnding(const deflineending: ShortString): ShortString;
      begin
        result:='\0A';
      end;




 {****************************************************************************}
 {                        LLVM Instruction writer                             }
 {****************************************************************************}

    { LLVM temporaries start at low numbers in every routine. Their names
      depend only on the register class and number, except for metadata. }
    var
      regnames: array[tregistertype,0..1023] of ansistring;

    function getregisterstring(reg: tregister): ansistring;
      var
        rt: tregistertype;
        sr: tsuperregister;
      begin
        rt:=getregtype(reg);
        if rt=R_METADATAREGISTER then
          exit('!"'+tllvmmetadata.getregstring(reg)+'"');
        sr:=getsupreg(reg);
        if (sr<=high(regnames[rt])) and (regnames[rt,sr]<>'') then
          exit(regnames[rt,sr]);
        if rt=R_TEMPREGISTER then
          result:='%tmp.'+tostr(sr)
        else
          result:='%reg.'+tostr(byte(rt))+'_'+tostr(sr);
        if sr<=high(regnames[rt]) then
          regnames[rt,sr]:=result;
      end;


    function getreferencealignstring(var ref: treference) : ansistring;
      begin
        result:=', align '+tostr(ref.alignment);
      end;


    function getreferencestring(var ref : treference; withalign: boolean) : ansistring;
      begin
        if assigned(ref.relsymbol) or
           (assigned(ref.symbol) and
            (ref.base<>NR_NO)) or
           (ref.index<>NR_NO) or
           (ref.offset<>0) then
          begin
            result:=' **(error ref: ';
            if assigned(ref.symbol) then
              result:=result+'sym='+ref.symbol.name+', ';
            if assigned(ref.relsymbol) then
              result:=result+'sym='+ref.relsymbol.name+', ';
            if ref.base=NR_NO then
              result:=result+'base=NR_NO, ';
            if ref.index<>NR_NO then
              result:=result+'index<>NR_NO, ';
            if ref.offset<>0 then
              result:=result+'offset='+tostr(ref.offset);
            result:=result+')**';
            internalerror(2013060203);
          end;
         if ref.base<>NR_NO then
           result:=getregisterstring(ref.base)
         else if assigned(ref.symbol) then
           result:=LlvmAsmSymName(ref.symbol)
         else
           result:='null';
         if withalign then
           result:=result+getreferencealignstring(ref);
      end;


   procedure TLLVMInstrWriter.writeparas(const paras: tfplist; asmblock: boolean);

     var
       hp: tai;
       para: pllvmcallpara;
       i: longint;
       tmpinline: cardinal;
       metadatakind: tmetadatakind;
       tmpasmblock: boolean;
     begin
       tmpinline:=1;
       tmpasmblock:=false;
       owner.writer.AsmWrite('(');
       for i:=0 to paras.count-1 do
         begin
           if i<>0 then
             owner.writer.AsmWrite(', ');
           para:=pllvmcallpara(paras[i]);
           if (lcp_metadata in para^.flags) and
              (para^.def<>llvm_metadatatype) then
             begin
               owner.writer.AsmWrite('metadata ')
             end;
           writetype(para^.def);
           if para^.valueext<>lve_none then
             owner.writer.AsmWrite(llvmvalueextension2str[para^.valueext]);
           if lcp_inreg in para^.flags then
             owner.writer.AsmWrite(' inreg');
           if lcp_byval in para^.flags then
             owner.writer.AsmWrite(llvmparatypeattr(' byval',para^.def,true));
           if lcp_sret in para^.flags then
             owner.writer.AsmWrite(llvmparatypeattr(' sret',para^.def,true));
           if asmblock and
              (([llvmflag_opaque_ptr_transition,llvmflag_opaque_ptr]*llvmversion_properties[current_settings.llvmversion])<>[]) and
              (para^.def.typ=pointerdef) then
             owner.writer.AsmWrite(llvmparatypeattr(' elementtype',para^.def,true));
           { For byval, this means "alignment on the stack" and of the passed source data.
             For other pointer parameters, this means "alignment of the passed source data" }
           if (para^.alignment<>std_param_align) or
              (para^.alignment<0) then
             begin
               owner.writer.AsmWrite(' align ');
               owner.writer.AsmWrite(tostr(abs(para^.alignment)));
             end;
           case para^.val.typ of
             top_reg:
               begin
                 owner.writer.AsmWrite(' ');
                 owner.writer.AsmWrite(getregisterstring(para^.val.register));
               end;
             top_ref:
               begin
                 owner.writer.AsmWrite(' ');
                 owner.writer.AsmWrite(llvmasmsymname(para^.val.sym));
               end;
             top_const:
               begin
                 owner.writer.AsmWrite(' ');
                 owner.writer.AsmWrite(tostr(para^.val.value));
               end;
             top_tai:
               begin
                 owner.writer.AsmWrite(' ');
                 tmpinline:=1;
                 tmpasmblock:=false;
                 hp:=para^.val.ai;
                 if para^.def<>llvm_metadatatype then
                   metadatakind:=mk_none
                 else
                   metadatakind:=mk_normal;
                 inc(owner.fdecllevel);
                 owner.WriteTai(false,false,metadatakind,tmpinline,tmpasmblock,hp);
                 dec(owner.fdecllevel);
               end;
             { empty records }
             top_undef:
               owner.writer.AsmWrite(' undef');
             else
               internalerror(2014010801);
           end;
         end;
       owner.writer.AsmWrite(')');
     end;


   function llvmdoubletostr(const d: double): TSymStr;
     type
       tdoubleval = record
         case byte of
           1: (d: double);
           2: (i: int64);
       end;
     begin
       { "When using the hexadecimal form, constants of types half,
         float, and double are represented using the 16-digit form shown
         above (which matches the IEEE754 representation for double)"

         And always in big endian form (sign bit leftmost)
       }
       result:='0x'+hexstr(tdoubleval(d).i,16);
     end;


{$ifdef cpuextended}
    function llvmextendedtostr(const bits: tllvmextendedbits): TSymStr;
      begin
        { hex format is always big endian in llvm }
        result:='0xK'+hexstr(bits.high,4)+hexstr(bits.low,16);
      end;

{$endif cpuextended}


   procedure TLLVMInstrWriter.writetype(def: tdef);
     begin
       with typenames[(ptruint(def) shr 4) and high(typenames)] do
         begin
           if key<>def then
             begin
               key:=def;
               value:=llvmencodetypename(def);
             end;
           owner.writer.AsmWrite(value);
         end;
     end;


   procedure TLLVMInstrWriter.writeoper(const o:toper; refwithalign: boolean);
     begin
       case o.typ of
         top_reg:
           owner.writer.AsmWrite(getregisterstring(o.reg));
         top_const:
           owner.writer.AsmWrite(tostr(int64(o.val)));
         top_ref:
           if o.ref^.refaddr=addr_full then
             begin
               if assigned(o.ref^.symbol) then
                 owner.writer.AsmWrite(LlvmAsmSymName(o.ref^.symbol))
               else
                 owner.writer.AsmWrite('null');
               if o.ref^.offset<>0 then
                 internalerror(2013060202);
             end
           else
             owner.writer.AsmWrite(getreferencestring(o.ref^,refwithalign));
         top_def:
           writetype(o.def);
         top_cond:
           owner.writer.AsmWrite(llvm_cond2str[o.cond]);
         top_fpcond:
           owner.writer.AsmWrite(llvm_fpcond2str[o.fpcond]);
         { LLVM requires hexadecimal forms for both float and double to use
           the double-precision representation, most significant digit first. }
         top_single:
           owner.writer.AsmWrite(llvmdoubletostr(o.sval));
         top_double:
           owner.writer.AsmWrite(llvmdoubletostr(o.dval));
         top_para:
           writeparas(o.paras,false);
         top_tai:
           if assigned(o.ai) then
             writetaioper(o.ai);
{$ifdef cpuextended}
         top_extended80:
           owner.writer.AsmWrite(llvmextendedtostr(o.eval));
{$endif cpuextended}
         top_undef:
           owner.writer.AsmWrite('undef');
         top_callingconvention:
           owner.writer.AsmWrite(llvm_callingconvention_name(o.callingconvention));
         else
           internalerror(2013060227);
       end;
     end;

   procedure TLLVMInstrWriter.writetaioper(ai: tai);
     var
       tmpinline: cardinal;
       tmpasmblock: boolean;
     begin
       tmpinline:=1;
       tmpasmblock:=false;
       owner.WriteTai(false,false,mk_none,tmpinline,tmpasmblock,ai);
     end;


   procedure TLLVMInstrWriter.WriteAsmRegisterAllocationClobbers(list: tasmlist);
     var
       hp: tai;
     begin
       hp:=tai(list.first);
       while assigned(hp) do
         begin
           if (hp.typ=ait_regalloc) and
              (tai_regalloc(hp).ratype=ra_alloc) then
             begin
               owner.writer.AsmWrite(',~{');
               owner.writer.AsmWrite(std_regname(tai_regalloc(hp).reg));
               owner.writer.AsmWrite('}');
             end;
           hp:=tai(hp.next);
         end;
     end;


  procedure TLLVMInstrWriter.WriteInstruction(hp: tai);
    var
      op: tllvmop;
      tmpstr: TSymStr;
      sep: string[2];
      i, opstart: longint;
      nested: boolean;
      opdone,
      done: boolean;

      procedure writeresult(withalign: boolean);
        begin
          nested:=(taillvm(hp).oper[0]^.typ=top_reg) and
                  (taillvm(hp).oper[0]^.reg=NR_NO);
          if not nested then
            begin
              writeoper(taillvm(hp).oper[0]^,withalign);
              owner.writer.AsmWrite(' = ');
            end;
        end;

    begin
      op:=taillvm(hp).llvmopcode;
      { we write everything immediately rather than adding it into a string,
        because operands may contain other tai that will also write things out
        (and their output must come after everything that was processed in this
         instruction, such as its opcode or previous operands) }
      if owner.fdecllevel=0 then
        owner.writer.AsmWrite(#9);
      sep:=' ';
      opdone:=false;
      done:=false;
      opstart:=0;
      nested:=false;
      case op of
        la_type:
           begin
             owner.writer.AsmWrite(llvmtypeidentifier(taillvm(hp).oper[0]^.def));
             owner.writer.AsmWrite(' = type ');
             owner.writer.AsmWrite(llvmencodetypedecl(taillvm(hp).oper[0]^.def));
             done:=true;
           end;
        la_ehbarrier:
          begin
{$ifdef aarch64}
            owner.writer.AsmWrite('invoke void asm sideeffect unwind "adr x30, 0f\0A0:", "~{lr},~{memory},~{fpsr},~{flags}"() to ');
{$else}
            owner.writer.AsmWrite('invoke void asm sideeffect unwind "nop", "~{memory},~{dirflag},~{fpsr},~{flags}"() to ');
{$endif}
            writeoper(taillvm(hp).oper[0]^,false);
            owner.writer.AsmWrite(' unwind ');
            writeoper(taillvm(hp).oper[1]^,false);
            done:=true;
          end;
{$ifdef wasm32}
        la_landingpad:
          begin
            { WebAssembly uses scoped EH IR. Leave the catch funclet before
              entering the Pascal handler: its ordinary control flow includes
              shared finally blocks, exits, and nested exception regions.
              Pascal class matching is performed by the RTL, so a single
              catch-all clause avoids the C++ LSDA/personality ABI. }
            tmpstr:=getregisterstring(taillvm(hp).oper[0]^.reg);
            delete(tmpstr,1,1);
            owner.writer.AsmWriteln('%wasm.cs.'+tmpstr+' = catchswitch within none [label %wasm.catch.'+tmpstr+'] unwind to caller');
            owner.writer.AsmWriteln('wasm.catch.'+tmpstr+':');
            owner.writer.AsmWriteln(#9+'%wasm.pad.'+tmpstr+' = catchpad within %wasm.cs.'+tmpstr+' [ptr null]');
            owner.writer.AsmWriteln(#9+'%wasm.exn.'+tmpstr+' = call ptr @llvm.wasm.get.exception(token %wasm.pad.'+tmpstr+')');
            owner.writer.AsmWriteln(#9+'catchret from %wasm.pad.'+tmpstr+' to label %wasm.caught.'+tmpstr);
            owner.writer.AsmWriteln('wasm.caught.'+tmpstr+':');
            owner.writer.AsmWrite(#9+'%'+tmpstr+' = insertvalue '+llvmencodetypename(taillvm(hp).oper[1]^.def)+' zeroinitializer, ptr %wasm.exn.'+tmpstr+', 0');
            done:=true;
          end;
{$endif wasm32}
        la_asmblock:
          begin
            owner.writer.AsmWrite('call void asm sideeffect "');
            owner.WriteFunctionInlineAsmList(taillvm(hp).oper[0]^.asmlist);
            owner.writer.AsmWrite('","');
            { we pass all accessed local variables as in/out address parameters,
              since we don't analyze the assembly code to determine what exactly
              happens to them; this is also compatible with the regular code
              generators, which always place local place local variables
              accessed from assembly code in memory }
            for i:=0 to taillvm(hp).oper[1]^.paras.Count-1 do
              begin
                owner.writer.AsmWrite('=*m,');
              end;
            owner.writer.AsmWrite('~{memory},~{fpsr},~{flags}');
            WriteAsmRegisterAllocationClobbers(taillvm(hp).oper[0]^.asmlist);
            owner.writer.AsmWrite('"');
            writeparas(taillvm(hp).oper[1]^.paras,true);
            done:=true;
          end;
        la_load,
        la_getelementptr:
          begin
            writeresult(false);
            opstart:=1;
            writeopcode(taillvm(hp));
            opdone:=true;
            if nested then
              owner.writer.AsmWrite(' (')
            else
              owner.writer.AsmWrite(' ');
            tmpstr:=llvmencodetypename(taillvm(hp).spilling_get_reg_type(0),op=la_getelementptr);
            owner.writer.AsmWrite(tmpstr);
            owner.writer.AsmWrite(',');
          end;
        la_atomicrmw:
          begin
            writeoper(taillvm(hp).oper[0]^,false);
            owner.writer.AsmWrite(' = atomicrmw ');
            case tllvmatomicop(taillvm(hp).oper[4]^.val) of
              lao_add: owner.writer.AsmWrite('add ');
              lao_sub: owner.writer.AsmWrite('sub ');
              lao_and: owner.writer.AsmWrite('and ');
              lao_or: owner.writer.AsmWrite('or ');
              lao_xor: owner.writer.AsmWrite('xor ');
              lao_xchg: owner.writer.AsmWrite('xchg ');
            end;
            owner.writer.AsmWrite(llvmencodetypename(cpointerdef.getreusable(taillvm(hp).oper[1]^.def))+' ');
            owner.writer.AsmWrite(getregisterstring(taillvm(hp).oper[2]^.reg)+', ');
            owner.writer.AsmWrite(llvmencodetypename(taillvm(hp).oper[1]^.def)+' ');
            owner.writer.AsmWrite(getregisterstring(taillvm(hp).oper[3]^.reg));
            case tllvmatomicordering(taillvm(hp).oper[5]^.val) of
              lao_monotonic: owner.writer.AsmWrite(' monotonic');
              lao_seq_cst: owner.writer.AsmWrite(' seq_cst');
            end;
            done:=true;
          end;
        la_cmpxchg:
          begin
            { Pascal's compare/exchange returns the old scalar value. Keep
              LLVM's auxiliary success result private to this instruction. }
            tmpstr:=getregisterstring(taillvm(hp).oper[0]^.reg)+'.cmpxchg';
            owner.writer.AsmWrite(tmpstr+' = cmpxchg ');
            owner.writer.AsmWrite(llvmencodetypename(cpointerdef.getreusable(taillvm(hp).oper[1]^.def))+' ');
            owner.writer.AsmWrite(getregisterstring(taillvm(hp).oper[2]^.reg)+', ');
            owner.writer.AsmWrite(llvmencodetypename(taillvm(hp).oper[1]^.def)+' '+getregisterstring(taillvm(hp).oper[3]^.reg)+', ');
            owner.writer.AsmWrite(llvmencodetypename(taillvm(hp).oper[1]^.def)+' '+getregisterstring(taillvm(hp).oper[4]^.reg));
            owner.writer.AsmWriteln(' seq_cst seq_cst');
            owner.writer.AsmWrite(getregisterstring(taillvm(hp).oper[0]^.reg)+' = extractvalue { '+llvmencodetypename(taillvm(hp).oper[1]^.def)+', i1 } '+tmpstr+', 0');
            done:=true;
          end;
        la_atomicload:
          begin
            owner.writer.AsmWrite(getregisterstring(taillvm(hp).oper[0]^.reg)+' = load atomic '+llvmencodetypename(taillvm(hp).oper[1]^.def)+', ');
            owner.writer.AsmWrite(llvmencodetypename(cpointerdef.getreusable(taillvm(hp).oper[1]^.def))+' '+getregisterstring(taillvm(hp).oper[2]^.reg));
            owner.writer.AsmWrite(' seq_cst, align '+tostr(taillvm(hp).oper[1]^.def.size));
            done:=true;
          end;
        la_atomicstore:
          begin
            owner.writer.AsmWrite('store atomic '+llvmencodetypename(taillvm(hp).oper[0]^.def)+' '+getregisterstring(taillvm(hp).oper[1]^.reg)+', ');
            owner.writer.AsmWrite(llvmencodetypename(cpointerdef.getreusable(taillvm(hp).oper[0]^.def))+' '+getregisterstring(taillvm(hp).oper[2]^.reg));
            owner.writer.AsmWrite(' seq_cst, align '+tostr(taillvm(hp).oper[0]^.def.size));
            done:=true;
          end;
        la_fence:
          begin
            owner.writer.AsmWrite('fence seq_cst');
            done:=true;
          end;
        la_ret, la_br, la_switch, la_indirectbr,
        la_resume,
        la_unreachable,
        la_store,
        la_catch,
        la_filter,
        la_cleanup:
          begin
            { instructions that never have a result }
          end;
        la_call,
        la_invoke:
          begin
            if taillvm(hp).oper[1]^.reg<>NR_NO then
              owner.writer.AsmWrite(getregisterstring(taillvm(hp).oper[1]^.reg)+' = ');
            opstart:=2;
            writeopcode(taillvm(hp));
            tmpstr:=llvm_callingconvention_name(taillvm(hp).oper[2]^.callingconvention);
            if tmpstr<>'' then
              begin
                owner.writer.AsmWrite(' ');
                owner.writer.AsmWrite(tmpstr);
              end;
            opdone:=true;
            owner.writer.AsmWrite(' ');
            owner.writer.AsmWrite(llvmencodetypename(taillvm(hp).oper[taillvm.callpdopernr]^.def,true));
            opstart:=4;
          end;
        la_blockaddress:
          begin
            { nested -> no type }
            if owner.fdecllevel = 0 then
              begin
                writeoper(taillvm(hp).oper[0]^,false);
                owner.writer.AsmWrite(' ');
              end;
            owner.writer.AsmWrite('blockaddress(');
            writeoper(taillvm(hp).oper[1]^,false);
            { writeoper would add a "label" qualifier, which blockaddress does
              not want }
            owner.writer.AsmWrite(',%');
            with taillvm(hp).oper[2]^ do
              begin
                if (typ<>top_ref) or
                   (ref^.refaddr<>addr_full) then
                  internalerror(2016112001);
                owner.writer.AsmWrite(ref^.symbol.name);
              end;
            nested:=true;
            done:=true;
          end;
        la_alloca:
          begin
            owner.writer.AsmWrite(getreferencestring(taillvm(hp).oper[0]^.ref^,false)+' = ');
            sep:=' ';
            opstart:=1;
          end;
        la_trunc, la_zext, la_sext, la_fptrunc, la_fpext,
        la_fptoui, la_fptosi, la_uitofp, la_sitofp,
        la_ptrtoint, la_inttoptr,
        la_bitcast:
          begin
            { destination can be empty in case of nested constructs, or
              data initialisers }
            writeresult(false);
            writeopcode(taillvm(hp));
            if not nested then
              owner.writer.AsmWrite(' ')
            else
              owner.writer.AsmWrite(' (');
            writeoper(taillvm(hp).oper[1]^,false);
            { if there's a tai operand, its def is used instead of an
              explicit def operand }
            if taillvm(hp).ops=4 then
              begin
                owner.writer.AsmWrite(' ');
                writeoper(taillvm(hp).oper[2]^,false);
                opstart:=3;
              end
            else
              opstart:=2;
            owner.writer.AsmWrite(' to ');
            writeoper(taillvm(hp).oper[opstart]^,false);
            done:=true;
          end
        else
          begin
            writeresult(true);
            sep:=' ';
            opstart:=1
          end;
      end;
      { process operands }
      if not done then
        begin
          if not opdone then
            begin
              writeopcode(taillvm(hp));
              if nested then
                owner.writer.AsmWrite(' (');
            end;
          if taillvm(hp).ops<>0 then
            begin
              for i:=opstart to taillvm(hp).ops-1 do
                begin
                   owner.writer.AsmWrite(sep);
                   { special invoke interjections: "to label X unwind label Y" }
                   if (op=la_invoke) then
                     case i of
                       6: owner.writer.AsmWrite('to ');
                       7: owner.writer.AsmWrite('unwind ');
                     end;

                   writeoper(taillvm(hp).oper[i]^,op in [la_load,la_store]);
                   if (taillvm(hp).oper[i]^.typ in [top_def,top_cond,top_fpcond]) or
                      (op in [la_call,la_invoke,la_landingpad,la_catch,la_filter,la_cleanup]) then
                     sep :=' '
                   else
                     sep:=', ';
                end;
            end;
        end;
      if op=la_alloca then
        owner.writer.AsmWrite(getreferencealignstring(taillvm(hp).oper[0]^.ref^));
      if assigned(taillvm(hp).dbg) then
        begin
          owner.writer.AsmWrite(', !dbg !');
          owner.writer.AsmWrite(tostr(taillvm(hp).dbg.id));
        end;
      if nested then
        owner.writer.AsmWrite(')')
      else if owner.fdecllevel=0 then
        owner.writer.AsmLn;
    end;

  procedure TLLVMInstrWriter.WriterInstructionMetadata(sep: TSymStr; metatai: tai);
    begin
      while assigned(metatai) do
        begin
          owner.writer.AsmWrite(sep);
          sep:=', ';
          writetaioper(metatai);
          metatai:=tai(metatai.next);
        end;
    end;


  procedure TLLVMInstrWriter.writeopcode(hp: taillvm);
    begin
      owner.writer.AsmWrite(llvm_op2str[hp.llvmopcode]);
      case hp.llvmopcode of
        la_load:
          if vol_read in hp.oper[2]^.ref^.volatility then
            owner.writer.AsmWrite(' volatile');
        la_store:
          if vol_write in hp.oper[3]^.ref^.volatility then
            owner.writer.AsmWrite(' volatile');
        else
          ;
      end;
    end;


{****************************************************************************}
{                          LLVM Assembler writer                              }
{****************************************************************************}

    destructor TLLVMAssember.Destroy;
      begin
        InstrWriter.free;
        ffuncinlasmdecorator.free;
        inherited destroy;
      end;


    procedure TLLVMAssember.WriteTree(p:TAsmList);
    var
      hp       : tai;
      InlineLevel : cardinal;
      asmblock: boolean;
      do_line  : boolean;
      replaceforbidden: boolean;
    begin
      if not assigned(p) then
       exit;
      replaceforbidden:=asminfo^.dollarsign<>'$';

      InlineLevel:=0;
      asmblock:=false;
      { lineinfo is only needed for al_procedures (PFV) }
      do_line:=(cs_asm_source in current_settings.globalswitches) or
               ((cs_lineinfo in current_settings.moduleswitches)
                 and (p=current_asmdata.asmlists[al_procedures]));
      hp:=tai(p.first);
      while assigned(hp) do
       begin
         prefetch(pointer(hp.next)^);
         if not(hp.typ in SkipLineInfo) then
          begin
            current_filepos:=tailineinfo(hp).fileinfo;
            { no line info for inlined code }
            if do_line and (inlinelevel=0) then
              WriteSourceLine(hp as tailineinfo);
          end;

         if hp.typ=ait_section then
           ResetSourceLines;

         WriteTai(replaceforbidden,do_line,mk_none,InlineLevel,asmblock,hp);
         hp:=tai(hp.next);
       end;
    end;


    procedure TLLVMAssember.WriteExtraHeader;
      begin
        writer.AsmWrite('target datalayout = "');
        writer.AsmWrite(target_info.llvmdatalayout);
        writer.AsmWriteln('"');
        writer.AsmWrite('target triple = "');
        writer.AsmWrite(targettriplet(triplet_llvm));
        writer.AsmWriteln('"');
{$ifdef wasm32}
        writer.AsmWriteln('declare ptr @llvm.wasm.get.exception(token) nounwind');
{$endif wasm32}
      end;


    procedure TLLVMAssember.WriteExtraFooter;
      begin
      end;


    procedure TLLVMAssember.WriteInstruction(hp: tai);
      begin

      end;


    procedure TLLVMAssember.WriteLlvmInstruction(hp: tai);
      begin
        InstrWriter.WriteInstruction(hp);
      end;


    procedure TLLVMAssember.WriteRealConst(hp: tai_realconst; do_line: boolean);
      begin
        if fdecllevel=0 then
          begin
            case tai_realconst(hp).realtyp of
              aitrealconst_s32bit:
                writer.AsmWriteLn(asminfo^.comment+'value: '+single2str(tai_realconst(hp).value.s32val));
              aitrealconst_s64bit:
                writer.AsmWriteLn(asminfo^.comment+'value: '+double2str(tai_realconst(hp).value.s64val));
{$ifdef cpuextended}
              aitrealconst_s80bit:
                writer.AsmWriteLn(asminfo^.comment+'value: '+extended2str(tai_realconst(hp).value.s80val));
{$endif cpuextended}
              aitrealconst_s64comp:
                writer.AsmWriteLn(asminfo^.comment+'value: '+extended2str(tai_realconst(hp).value.s64compval));
              else
                internalerror(2014050603);
            end;
            internalerror(2016120202);
          end;
        case hp.realtyp of
          aitrealconst_s32bit:
            writer.AsmWrite(llvmdoubletostr(hp.value.s32val));
          aitrealconst_s64bit:
            writer.AsmWriteln(llvmdoubletostr(hp.value.s64val));
{$ifdef cpuextended}
          aitrealconst_s80bit:
            writer.AsmWrite(llvmextendedtostr(hp.value.s80bits));
{$endif defined(cpuextended)}
          aitrealconst_s64comp:
            { handled as int64 most of the time in llvm }
            writer.AsmWrite(tostr(round(hp.value.s64compval)));
          else
            internalerror(2014062401);
        end;
      end;


    procedure TLLVMAssember.WriteOrdConst(hp: tai_const; inmetadatakind: tmetadatakind);
      var
        consttyp: taiconst_type;
      begin
        if fdecllevel=0 then
          internalerror(2016120203);
        consttyp:=hp.consttype;
        case consttyp of
          aitconst_got,
          aitconst_gotoff_symbol,
          aitconst_uleb128bit,
          aitconst_sleb128bit,
          aitconst_rva_symbol,
          aitconst_secrel32_symbol,
          aitconst_darwin_dwarf_delta32,
          aitconst_darwin_dwarf_delta64,
          aitconst_half16bit,
          aitconst_gs:
            internalerror(2014052901);
          aitconst_128bit,
          aitconst_64bit,
          aitconst_32bit,
          aitconst_16bit,
          aitconst_8bit,
          aitconst_16bit_unaligned,
          aitconst_32bit_unaligned,
          aitconst_64bit_unaligned:
            begin
              if fdecllevel=0 then
                writer.AsmWrite(asminfo^.comment);
              { can't have compile-time differences between symbols; these are
                normally for PIC, but llvm takes care of that for us }
              if assigned(hp.endsym) then
                internalerror(2014052902);
              if assigned(hp.sym) then
                begin
                  writer.AsmWrite(LlvmAsmSymName(hp.sym));
                  { can't have offsets }
                  if hp.value<>0 then
                    if fdecllevel<>0 then
                      internalerror(2014052903)
                    else
                      writer.AsmWrite(' -- symbol offset: ' + tostr(hp.value));
                end
              else if inmetadatakind=mk_specialised_bool then
                begin
                  if hp.value=0 then
                    writer.AsmWrite('false')
                  else
                    writer.AsmWrite('true')
                end
              else if (hp.value=0) and
                      (inmetadatakind=mk_none) then
                writer.AsmWrite('zeroinitializer')
              else if inmetadatakind=mk_specialised_qword then
                writer.AsmWrite(tostr(qword(hp.value)))
              else
                writer.AsmWrite(tostr(hp.value));
{
              // activate in case of debugging IE 2016120203
              if fdecllevel=0 then
                writer.AsmLn;
}
            end;
          else
            internalerror(2007042504);
        end;
      end;


    procedure TLLVMAssember.WriteTai(const replaceforbidden: boolean; const do_line: boolean; inmetadatakind: tmetadatakind; var InlineLevel: cardinal; var asmblock: boolean; var hp: tai);

      procedure WriteLinkageVibilityFlags(bind: TAsmSymBind; is_definition: boolean);
        begin
          { re-declaration of a symbol defined in the current module (in an
            assembler block) }
          if not is_definition then
            begin
              writer.AsmWrite(' external');
              exit;
            end;
          case bind of
             AB_EXTERNAL,
             AB_EXTERNAL_INDIRECT:
               writer.AsmWrite(' external');
             AB_COMMON:
               writer.AsmWrite(' common');
             AB_LOCAL:
               writer.AsmWrite(' internal');
             AB_GLOBAL,
             AB_INDIRECT:
               ;
             AB_WEAK_EXTERNAL:
               writer.AsmWrite(' extern_weak');
             AB_PRIVATE_EXTERN:
               writer.AsmWrite(' hidden')
             else
               internalerror(2014020104);
           end;
        end;


      procedure WriteFunctionFlags(pd: tprocdef; is_definition: boolean);
{$ifdef wasm32}
        var
          exported: tai;
          wasmexport: ansistring;

        procedure WriteWasmAttribute(const name,value: ansistring);
          var
            i: longint;
          begin
            writer.AsmWrite(' "'+name+'"="');
            for i:=1 to length(value) do
              if (ord(value[i])<32) or (ord(value[i])>126) or
                 (value[i] in ['"','\']) then
                writer.AsmWrite('\'+hexstr(ord(value[i]),2))
              else
                writer.AsmWrite(value[i]);
            writer.AsmWrite('"');
          end;
{$endif wasm32}
        begin
{$if defined(i386) or defined(x86_64)}
          { Bitcode assembled from IR does not inherit Clang's command-line
            ISA selection. Record it on definitions so LTO retains the same
            instruction set as the per-unit compilation. }
          if is_definition then
{$ifdef x86_64}
            case current_settings.fputype of
              fpu_x86_64_v1:
                writer.AsmWrite(' "target-cpu"="x86-64"');
              fpu_x86_64_v2,fpu_x86_64_v3,fpu_x86_64_v4:
                writer.AsmWrite(' "target-cpu"="'+fputypestrllvm[current_settings.fputype]+'"');
              else
{$endif x86_64}
                if fputypestrllvm[current_settings.fputype]<>'' then
                  writer.AsmWrite(' "target-features"="+'+fputypestrllvm[current_settings.fputype]+'"');
{$ifdef x86_64}
            end;
{$endif x86_64}
{$endif i386 or x86_64}
{$ifdef aarch64}
          { clang's -march option controls code generation, but does not
            preserve the architecture in bitcode assembled from LLVM IR.
            LTO needs it on each definition, including assembler routines.
            A declaration may refer to a unit built for another architecture. }
          if is_definition and (ftargetfeatures<>'') then
            writer.AsmWrite(' "target-features"="'+ftargetfeatures+'"');
{$endif aarch64}
{$ifdef arm}
          { Clang's -mfpu option is not retained when assembling LTO bitcode.
            Preserve the D16 baseline instead of inheriting Android's NEON
            default at link time. Declarations must not override the callee. }
          if is_definition and (current_settings.fputype=fpu_vfpv3_d16) then
            writer.AsmWrite(' "target-features"="+fp64,+vfp2,+vfp2sp,+vfp3d16,+vfp3d16sp,-d32,-neon,-vfp3,-vfp3sp,-vfp4,-vfp4d16,-vfp4d16sp,-vfp4sp,-fp-armv8,-fp-armv8d16,-fp-armv8d16sp,-fp-armv8sp,-fp16,-fp16fml,-fullfp16"');
{$endif arm}
{$ifdef wasm32}
          if is_definition then
            begin
              if ts_wasm_threads in current_settings.targetswitches then
                WriteWasmAttribute('target-features','+bulk-memory,+mutable-globals,+exception-handling,+atomics')
              else
                WriteWasmAttribute('target-features','+bulk-memory,+mutable-globals,+exception-handling');
            end;
          if not is_definition and (po_external in pd.procoptions) and
             assigned(pd.import_dll) then
            begin
              WriteWasmAttribute('wasm-import-module',pd.import_dll^);
              if assigned(pd.import_name) then
                WriteWasmAttribute('wasm-import-name',pd.import_name^);
            end;
          if is_definition and assigned(current_asmdata.asmlists[al_exports]) then
            begin
              wasmexport:='';
              exported:=tai(current_asmdata.asmlists[al_exports].first);
              while assigned(exported) do
                begin
                  if (exported.typ=ait_export_name) and
                     (tai_export_name(exported).intname=pd.mangledname) then
                    begin
                      if (wasmexport<>'') and (wasmexport<>tai_export_name(exported).extname) then
                        Message1(option_unsupported_target_for_feature,'multiple WebAssembly export names for one LLVM function');
                      wasmexport:=tai_export_name(exported).extname;
                    end;
                  exported:=tai(exported.next);
                end;
              if wasmexport<>'' then
                WriteWasmAttribute('wasm-export-name',wasmexport);
            end;
{$endif wasm32}
          { function attributes }
          if (pos('FPC_SETJMP',upper(pd.mangledname))<>0) or
             (pd.mangledname=(target_info.cprefix+'setjmp')) then
            writer.AsmWrite(' returns_twice');
          if (([po_noinline,po_assembler]* pd.procoptions) <> []) or
             (pio_inline_forbidden in pd.implprocoptions) then
            writer.AsmWrite(' noinline')
          else if po_inline in pd.procoptions then
            writer.AsmWrite(' inlinehint');

          { ensure that functions that happen to have the same name as a
            standard C library function, but which are implemented in Pascal,
            are not considered to have the same semantics as the C function with
            the same name }
          if not(po_external in pd.procoptions) then
            writer.AsmWrite(' nobuiltin');
          if po_noreturn in pd.procoptions then
            writer.AsmWrite(' noreturn');
          if pio_thunk in pd.implprocoptions then
            writer.AsmWrite(' "thunk"');
          if llvmflag_null_pointer_valid_new in llvmversion_properties[current_settings.llvmversion] then
            writer.AsmWrite(' null_pointer_is_valid')
          else
            writer.AsmWrite(' "null-pointer-is-valid"="true"');
          { WebAssembly has no observable FP environment. Marking its
            functions strictfp makes LLVM synthesize unsupported constrained
            comparisons when inlining. Ordinary FP still forbids fast-math
            reassociation and contraction unless explicitly requested. }
{$ifndef wasm32}
          if not(pio_fastmath in pd.implprocoptions) then
            writer.AsmWrite(' strictfp');
{$endif}
          if cs_sanitize_address in current_settings.moduleswitches then
            writer.AsmWrite(' sanitize_address');
          if po_assembler in pd.procoptions then
            writer.AsmWrite(' naked');
        end;

      procedure WriteTypedConstData(hp: tai_abstracttypedconst; metadatakind: tmetadatakind);
        var
          p: tai_abstracttypedconst;
          pval: tai;
          defstr: TSymStr;
          first, gotstring, isspecialised: boolean;
        begin
          if (hp.def<>llvm_metadatatype) and (metadatakind<mk_specialised) then
            begin
              defstr:=llvmencodetypename(hp.def)
            end
          else
            begin
              defstr:=''
            end;
          { write the struct, array or simple type }
          case hp.adetyp of
            tck_record:
              begin
                if metadatakind=mk_none then
                  begin
                    writer.AsmWrite(defstr);
                    if not(df_llvm_no_struct_packing in hp.def.defoptions) then
                      writer.AsmWrite(' <{')
                    else
                      writer.AsmWrite(' {')
                  end
                else
                  begin
                    writer.AsmWrite(' !{');
                  end;
                first:=true;
                for p in tai_aggregatetypedconst(hp) do
                  begin
                    if not first then
                      writer.AsmWrite(', ')
                    else
                      first:=false;
                    WriteTypedConstData(p,metadatakind);
                  end;
                if metadatakind=mk_none then
                  begin
                    if not(df_llvm_no_struct_packing in hp.def.defoptions) then
                      writer.AsmWrite(' }>')
                    else
                      writer.AsmWrite(' }')
                  end
                else
                  begin
                    writer.AsmWrite(' }');
                  end;
              end;
            tck_array:
              begin
                if metadatakind=mk_none then
                  begin
                    writer.AsmWrite(defstr);
                  end;
                first:=true;
                gotstring:=false;
                for p in tai_aggregatetypedconst(hp) do
                  begin
                    if not first then
                      writer.AsmWrite(', ')
                    else
                      begin
                        writer.AsmWrite(' ');
                        if (tai_abstracttypedconst(p).adetyp=tck_simple) and
                           assigned(tai_simpletypedconst(p).val) and
                           (tai_simpletypedconst(p).def<>charpointertype) and
                           (tai_simpletypedconst(p).val.typ=ait_string) then
                          begin
                            gotstring:=true;
                          end
                        else
                          begin
                            if metadatakind=mk_none then
                              begin
                                writer.AsmWrite('[');
                              end
                            else
                              begin
                                writer.AsmWrite('!{');
                              end;
                          end;
                        first:=false;
                      end;
                    { cannot concat strings and other things }
                    if gotstring and
                       (metadatakind=mk_none) and
                       ((tai_abstracttypedconst(p).adetyp<>tck_simple) or
                        (tai_simpletypedconst(p).val.typ<>ait_string)) then
                      internalerror(2014062701);
                    WriteTypedConstData(p,metadatakind);
                  end;
                if not gotstring then
                  begin
                    if first then
                      begin
                        if metadatakind=mk_none then
                          begin
                            writer.AsmWrite(' [');
                          end
                        else
                          begin
                            writer.AsmWrite(' !{');
                          end;
                      end;
                    if metadatakind=mk_none then
                      begin
                        writer.AsmWrite(']');
                      end
                    else
                      begin
                        writer.AsmWrite('}');
                      end;
                  end;
              end;
            tck_simple:
              begin
                pval:=tai_simpletypedconst(hp).val;
                if not assigned(pval) then
                  begin
                    if metadatakind>=mk_normal then
                      writer.asmWrite('null')
                    else
                      internalerror(2022041301);
                    exit;
                  end;
                if (pval.typ<>ait_string) and
                   (defstr<>'') then
                  begin
                    writer.AsmWrite(defstr);
                    writer.AsmWrite(' ');
                  end;
                WriteTai(replaceforbidden,do_line,metadatakind,InlineLevel,asmblock,pval);
              end;
          end;
        end;

      procedure WriteString(hp: tai_string);
        var
          i: longint;
          s: string;
          ch: ansichar;
          endQuotes: boolean;
        begin
          if fdecllevel=0 then
            internalerror(2016120201);
          endQuotes:=true;
          case inmetadatakind of
            mk_none:
              writer.AsmWrite('c"');
            mk_normal:
              writer.AsmWrite('!"');
            mk_specialised:
              writer.AsmWrite('"');
            mk_specialised_bool:
              internalerror(2022041201);
            mk_specialised_qword:
              internalerror(2026120901);
            mk_specialised_enum:
              endQuotes:=false;
          end;
          for i:=1 to tai_string(hp).len do
           begin
             ch:=tai_string(hp).str[i-1];
             case ch of
                       #0, {This can't be done by range, because a bug in FPC}
                  #1..#31,
               #128..#255,
                      '"',
                      '\' : s:='\'+hexStr(ord(ch),2);
             else
               s:=ch;
             end;
             writer.AsmWrite(s);
           end;
          if endQuotes then
            writer.AsmWrite('"');
        end;

      procedure WriteSpecialisedMetadataNode(hp: tai_llvmspecialisedmetadatanode);
        var
          element: tai_abstracttypedconst;
          specialised_element: tllvmspecialisedmetaitem;
          s: shortstring;
          metadatakind: tmetadatakind;
          first: boolean;
        begin
          if hp is tai_llvmlocation then
            begin
              writer.AsmWrite(' !DILocation(line: ');
              writer.AsmWrite(tostr(tai_llvmlocation(hp).line));
              if tai_llvmlocation(hp).hascolumn then
                begin
                  writer.AsmWrite(', column: ');
                  writer.AsmWrite(tostr(tai_llvmlocation(hp).column));
                end;
              writer.AsmWrite(', scope: !');
              writer.AsmWrite(tostr(tai_llvmlocation(hp).scope.id));
              writer.AsmWrite(')');
              exit;
            end;
          if hp.IsDistinct then
            writer.AsmWrite(' distinct !')
          else
            writer.AsmWrite(' !');
          str(hp.kind,s);
          writer.AsmWrite(s);
          writer.AsmWrite('(');
          first:=true;
          for element in hp do
            begin
              if not first then
                writer.AsmWrite(', ')
              else
                first:=false;
              specialised_element:=tllvmspecialisedmetaitem(element);
              if specialised_element.itemname<>'' then
                begin
                  writer.AsmWrite(specialised_element.itemname);
                  writer.AsmWrite(': ');
                end;
              case specialised_element.itemkind of
                lsmik_boolean:
                  metadatakind:=mk_specialised_bool;
                lsmik_enum:
                  metadatakind:=mk_specialised_enum;
                lsmik_qword:
                  metadatakind:=mk_specialised_qword;
                else
                  metadatakind:=mk_specialised;
              end;
              WriteTypedConstData(specialised_element,metadatakind);
            end;
            writer.AsmWrite(')');
        end;

      procedure WriteLlvmMetadataNode(hp: tai_llvmbasemetadatanode);
        begin
          { must only appear at the top level }
          if fdecllevel<>0 then
            internalerror(2019050111);
          writer.AsmWrite('!');
          writer.AsmWrite(tai_llvmbasemetadatanode(hp).name);
          writer.AsmWrite(' =');
          inc(fdecllevel);
          if hp.isspecialised then
            WriteSpecialisedMetadataNode(tai_llvmspecialisedmetadatanode(hp))
          else
            WriteTypedConstData(hp,mk_normal);
          writer.AsmLn;
          dec(fdecllevel);
        end;

      var
        hp2: tai;
        sstr: TSymStr;
        i: longint;
      begin
        case hp.typ of
          ait_align,
          ait_section :
            begin
              { ignore, specified as part of declarations -- don't write
                comment, because could appear in the middle of an aggregate
                constant definition }
            end;

          ait_datablock :
            begin
              writer.AsmWrite(asminfo^.comment);
              writer.AsmWriteln('datablock');
            end;

          ait_const:
            begin
              WriteOrdConst(tai_const(hp),inmetadatakind);
            end;

          ait_realconst :
            begin
              WriteRealConst(tai_realconst(hp), do_line);
            end;

          ait_string :
            begin
              WriteString(tai_string(hp));
            end;

          ait_label :
            begin
              if not asmblock and
                 (tai_label(hp).labsym.is_used) then
                begin
                  if (tai_label(hp).labsym.bind=AB_PRIVATE_EXTERN) then
                    begin
                     { should be emitted as part of the variable/function def }
                     internalerror(2013010703);
                   end;
                 if tai_label(hp).labsym.bind in [AB_GLOBAL, AB_PRIVATE_EXTERN] then
                   begin
                     { should be emitted as part of the variable/function def }
                     //internalerror(2013010704);
                     writer.AsmWriteln(asminfo^.comment+'global/privateextern label: '+tai_label(hp).labsym.name);
                   end;
                 if replaceforbidden then
                   writer.AsmWrite(ApplyAsmSymbolRestrictions(tai_label(hp).labsym.name))
                 else
                   writer.AsmWrite(tai_label(hp).labsym.name);
                 writer.AsmWriteLn(':');
               end;
            end;

          ait_symbol :
            begin
              if fdecllevel=0 then
                writer.AsmWrite(asminfo^.comment);
              writer.AsmWriteln(LlvmAsmSymName(tai_symbol(hp).sym));
              { todo }
              if tai_symbol(hp).has_value then
                internalerror(2014062402);
            end;
          ait_llvmdecl:
            begin
              if (taillvmdecl(hp).def.typ=procdef) or
                 ((taillvmdecl(hp).namesym.typ=AT_FUNCTION) and
                  (taillvmdecl(hp).def.typ=procvardef)) then
                begin
                  if not(ldf_definition in taillvmdecl(hp).flags) then
                    begin
                      writer.AsmWrite('declare');
                      writer.AsmWrite(llvmencodeproctype(tabstractprocdef(taillvmdecl(hp).def), taillvmdecl(hp).namesym.name, lpd_decl));
                      if taillvmdecl(hp).def.typ=procdef then
                        WriteFunctionFlags(tprocdef(taillvmdecl(hp).def),false);
                      writer.AsmLn;
                    end
                  else
                    begin
                      writer.AsmWrite('define');
                      if ldf_weak in taillvmdecl(hp).flags then
                        writer.AsmWrite(' weak');
                      WriteLinkageVibilityFlags(taillvmdecl(hp).namesym.bind, true);
                      writer.AsmWrite(llvmencodeproctype(tprocdef(taillvmdecl(hp).def), '', lpd_def));
                      WriteFunctionFlags(tprocdef(taillvmdecl(hp).def),true);
                      if assigned(tprocdef(taillvmdecl(hp).def).personality) then
                        begin
                          if not(llvmflag_opaque_ptr in llvmversion_properties[current_settings.llvmversion]) then
                            begin
                              writer.AsmWrite(' personality i8* bitcast (');
                              writer.AsmWrite(llvmencodeproctype(tprocdef(taillvmdecl(hp).def).personality, '', lpd_procvar));
                              writer.AsmWrite('* ');
                              writer.AsmWrite(llvmmangledname(tprocdef(taillvmdecl(hp).def).personality.mangledname));
                              writer.AsmWrite(' to i8*)');
                            end
                          else
                            begin
                              writer.AsmWrite(' personality ptr ');
                              writer.AsmWrite(llvmmangledname(tprocdef(taillvmdecl(hp).def).personality.mangledname));
                            end;
                        end;
                      InstrWriter.WriterInstructionMetadata(' ', taillvmdecl(hp).metadata);
                      writer.AsmWriteln(' {');
                    end;
                end
              else
                begin
                  writer.AsmWrite(LlvmAsmSymName(taillvmdecl(hp).namesym));
                  writer.AsmWrite(' =');
                  if ldf_weak in taillvmdecl(hp).flags then
                    writer.AsmWrite(' weak');
                  if ldf_appending in taillvmdecl(hp).flags then
                    writer.AsmWrite(' appending');
                  WriteLinkageVibilityFlags(taillvmdecl(hp).namesym.bind, ldf_definition in taillvmdecl(hp).flags);
                  writer.AsmWrite(' ');
                  if (ldf_tls in taillvmdecl(hp).flags) then
                    writer.AsmWrite('thread_local ');
                  if ldf_unnamed_addr in taillvmdecl(hp).flags then
                    writer.AsmWrite('unnamed_addr ');
                  if taillvmdecl(hp).sec in [sec_rodata,sec_rodata_norel] then
                    writer.AsmWrite('constant ')
                  else
                    writer.AsmWrite('global ');
                  if not assigned(taillvmdecl(hp).initdata) then
                    begin
                      writer.AsmWrite(llvmencodetypename(taillvmdecl(hp).def));
                      if ldf_definition in taillvmdecl(hp).flags then
                        writer.AsmWrite(' zeroinitializer');
                    end
                  else
                    begin
                      inc(fdecllevel);
                      { can't have an external symbol with initialisation data }
                      if taillvmdecl(hp).namesym.bind in [AB_EXTERNAL, AB_WEAK_EXTERNAL] then
                        internalerror(2014052905);
                      { bitcast initialisation data to the type of the constant }
                      { write initialisation data }
                      hp2:=tai(taillvmdecl(hp).initdata.first);
                      while assigned(hp2) do
                        begin
                          WriteTai(replaceforbidden,do_line,inmetadatakind,InlineLevel,asmblock,hp2);
                          hp2:=tai(hp2.next);
                        end;
                      dec(fdecllevel);
                    end;
                  { custom section name? }
                  case taillvmdecl(hp).sec of
                    sec_user:
                      begin
                        writer.AsmWrite(', section "');
                        writer.AsmWrite(taillvmdecl(hp).secname);
                        writer.AsmWrite('"');
                      end;
                    low(TObjCAsmSectionType)..high(TObjCAsmSectionType):
                      begin
                        writer.AsmWrite(', section "');
                        writer.AsmWrite(objc_section_name(taillvmdecl(hp).sec));
                        writer.AsmWrite('"');
                      end;
                    else
                      ;
                  end;
                  { sections whose name starts with 'llvm.' are for LLVM
                    internal use and don't have an alignment }
                  if pos('llvm.',taillvmdecl(hp).secname)<>1 then
                    begin
                      { alignment }
                      writer.AsmWrite(', align ');
                      writer.AsmWrite(tostr(taillvmdecl(hp).alignment));
                    end;
                  { address sanitizer adds a red zone after global variables,
                    while vectorized sections like resource strings are indexed
                    like arrays by Pascal code -> the red zones completely mess
                    up this indexing }
                  if (ldf_vectorized in (taillvmdecl(hp).flags)) and
                     (cs_sanitize_address in current_settings.moduleswitches) and
                     (llvmflag_sanitizer_attributes in llvmversion_properties[current_settings.llvmversion]) then
                    begin
                      writer.AsmWrite(', no_sanitize_address')
                    end;
                  InstrWriter.WriterInstructionMetadata(', ',taillvmdecl(hp).metadata);
                  writer.AsmLn;
                end;
            end;
{$ifdef wasm32}
          { Function exports are attached to their LLVM definitions above. }
          ait_export_name:
            if tai_export_name(hp).symstype<>ie_Func then
              Message1(option_unsupported_target_for_feature,'LLVM WebAssembly exports other than functions');
{$endif wasm32}
          ait_llvmalias:
            begin
              writer.AsmWrite(LlvmAsmSymName(taillvmalias(hp).newsym));
              writer.AsmWrite(' = alias ');
              WriteLinkageVibilityFlags(taillvmalias(hp).bind, true);
              if taillvmalias(hp).def.typ=procdef then
                sstr:=llvmencodeproctype(tabstractprocdef(taillvmalias(hp).def), '', lpd_alias)
              else
                sstr:=llvmencodetypename(taillvmalias(hp).def);
              writer.AsmWrite(sstr);
              writer.AsmWrite(', ');
              if not(llvmflag_opaque_ptr in llvmversion_properties[current_settings.llvmversion]) then
                begin
                  writer.AsmWrite(sstr);
                  writer.AsmWrite('* ');
                end
              else
                begin
                  writer.AsmWrite('ptr ');
                end;
              writer.AsmWriteln(LlvmAsmSymName(taillvmalias(hp).oldsym));
            end;
          ait_llvmmetadatanode:
            begin
              WriteLlvmMetadataNode(tai_llvmbasemetadatanode(hp));
            end;
          ait_llvmmetadatareftypedconst:
            begin
              { must only appear as an element in a typed const }
              if fdecllevel=0 then
                internalerror(2019050110);
              writer.AsmWrite('!');
              writer.AsmWrite(tai_llvmbasemetadatanode(tai_llvmmetadatareftypedconst(hp).val).name);
            end;
          ait_llvmmetadatarefoperand:
            begin
              inc(fdecllevel);
              writer.AsmWrite('!');
              writer.AsmWrite(tai_llvmmetadatareferenceoperand(hp).id);
              writer.AsmWrite(' ');
              hp2:=tai_llvmmetadatareferenceoperand(hp).value;
              WriteTai(replaceforbidden,do_line,mk_normal,inlinelevel,asmblock,hp2);
              dec(fdecllevel);
            end;
          ait_symbolpair:
            begin
              { should be emitted as part of the symbol def }
              internalerror(2013010708);
            end;

          ait_symbol_end :
            begin
              if tai_symbol_end(hp).sym.typ=AT_FUNCTION then
                writer.AsmWriteln('}')
              else
                writer.AsmWriteln('; ait_symbol_end error, should not be generated');
//                internalerror(2013010711);
            end;

          ait_instruction :
            begin
              WriteInstruction(hp);
            end;

          ait_llvmins:
            begin
              WriteLlvmInstruction(hp);
            end;

          ait_stab :
            begin
              internalerror(2013010712);
            end;

          ait_force_line,
          ait_function_name :
            ;

          ait_cutobject :
            begin
            end;

          ait_marker :
            case
              tai_marker(hp).kind of
                mark_NoLineInfoStart:
                  inc(InlineLevel);
                mark_NoLineInfoEnd:
                  dec(InlineLevel);
                { these cannot be nested }
                mark_AsmBlockStart:
                  asmblock:=true;
                mark_AsmBlockEnd:
                  asmblock:=false;
                else
                  ;
              end;

          ait_directive :
            begin
              { CPU directive is commented out for the LLVM }
              if tai_directive(hp).directive=asd_cpu then
                writer.AsmWrite(asminfo^.comment);
              WriteDirectiveName(tai_directive(hp).directive);
              if tai_directive(hp).name <>'' then
                writer.AsmWrite(tai_directive(hp).name);
              if fdecllevel<>0 then
                internalerror(2015090602);
              writer.AsmLn;
            end;

          ait_seh_directive :
            begin
              internalerror(2013010713);
            end;
          ait_typedconst:
            begin
              WriteTypedConstData(tai_abstracttypedconst(hp),inmetadatakind);
            end
          else
            if not WriteComments(hp) then
              internalerror(2019012010);
        end;
      end;


    constructor TLLVMAssember.CreateWithWriter(info: pasminfo; wr: TExternalAssemblerOutputFile; freewriter, smart: boolean);
{$ifdef aarch64}
      const
        archfeatures: array[tcputype] of string[8] =
          ('', '+v8a', '+v8a', '+v8.1a', '+v8.2a', '+v8.3a', '+v8.4a',
           '+v8.5a', '+v8.6a', '+v8.7a', '+v8.8a', '+v8.9a');
        feature: array[tcpuflags] of string[8] =
          ('lse', 'dotprod', 'crypto', 'aes', 'sha2', 'sha3', 'sm4',
           'spe', 'mte', 'tme', 'pauth', 'cssc');
      var
        flag: tcpuflags;
{$endif}
      begin
        inherited;
        InstrWriter:=TLLVMInstrWriter.create(self);
{$ifdef aarch64}
        ftargetfeatures:=archfeatures[current_settings.cputype];
        for flag in cpu_capability_overrides[current_settings.cputype] do
          if flag in cpu_capabilities[current_settings.cputype] then
            ftargetfeatures:=ftargetfeatures+',+'+feature[flag]
          else
            ftargetfeatures:=ftargetfeatures+',-'+feature[flag];
{$endif}
      end;


    procedure TLLVMAssember.WriteDirectiveName(dir: TAsmDirective);
      begin
        writer.AsmWrite('.'+directivestr[dir]+' ');
      end;


    procedure TLLVMAssember.WriteAsmList;
      var
        hal : tasmlisttype;
        a: TExternalAssembler;
        decorator: TLLVMModuleInlineAssemblyDecorator;
      begin
        WriteExtraHeader;

        for hal:=low(TasmlistType) to high(TasmlistType) do
          begin
            if not assigned(current_asmdata.asmlists[hal]) or
               current_asmdata.asmlists[hal].Empty then
              continue;
            writer.AsmWriteLn(asminfo^.comment+'Begin asmlist '+AsmlistTypeStr[hal]);
            if (hal<>al_dwarf_frame) and
               not((hal=al_exports) and (target_info.system in systems_windows)) then
              writetree(current_asmdata.asmlists[hal])
            else
              begin
                { write using the target-specific external assembler
                  writer, filtered using the LLVM module-level assembly
                  decorator }
                decorator:=TLLVMModuleInlineAssemblyDecorator.Create;
                writer.decorator:=decorator;
                a:=GetExternalGnuAssemblerWithAsmInfoWriter(asminfo,writer);
                a.WriteTree(current_asmdata.asmlists[hal]);
                writer.decorator:=nil;
                decorator.free;
                a.free;
              end;
            writer.AsmWriteLn(asminfo^.comment+'End asmlist '+AsmlistTypeStr[hal]);
          end;

        writer.AsmLn;
      end;


    procedure TLLVMAssember.WriteFunctionInlineAsmList(list: tasmlist);
      var
        a: TExternalAssembler;
      begin
        if not assigned(ffuncinlasmdecorator) then
          ffuncinlasmdecorator:=TLLVMFunctionInlineAssemblyDecorator.create;
        if assigned(writer.decorator) then
          internalerror(2016110201);
        writer.decorator:=ffuncinlasmdecorator;
        a:=GetExternalGnuAssemblerWithAsmInfoWriter(asminfo,writer);
        a.WriteTree(list);
        a.free;
        writer.decorator:=nil;
      end;



{****************************************************************************}
{                          LLVM Instruction Writer                           }
{****************************************************************************}

     constructor TLLVMInstrWriter.create(_owner: TLLVMAssember);
       begin
         inherited create;
         owner := _owner;
       end;


{****************************************************************************}
{                               clang Assember                               }
{****************************************************************************}

    function TLLVMClangAssember.MakeCmdLine: TCmdStr;
      var
        wpostr,
        optstr: TCmdStr;
      begin
        wpostr:='';
        if cs_lto in current_settings.moduleswitches then
          begin
            case fnextpass of
              0:
                begin
                  ObjFileName:=ChangeFileExt(ObjFileName,'.bc');
                  wpostr:=' -flto';
                end;
              1:
                begin
                  ObjFileName:=ChangeFileExt(ObjFileName,'.o');
                end;
            end;
          end;
        result:=inherited;
        if cs_opt_level3 in current_settings.optimizerswitches then
          optstr:='-O3'
        else if cs_opt_level2 in current_settings.optimizerswitches then
          optstr:='-O2'
        else if cs_opt_level1 in current_settings.optimizerswitches then
          optstr:='-O1'
        else
          optstr:='-O0';
        optstr:=optstr+wpostr;
        { LLVM's i386 COFF assembler normally treats every name beginning
          with L as a temporary label. Pascal unit names such as Location
          must retain their exact external symbol spelling. }
        if target_info.system=system_i386_win32 then
          optstr:=optstr+' -Wa,-L';
{$ifdef wasm32}
        { Let Clang select the backend options for native EH. New LLVM
          versions have removed the internal -wasm-enable-eh switch. }
        optstr:=optstr+' -fwasm-exceptions -mbulk-memory';
        if ts_wasm_native_exnref_exceptions in current_settings.targetswitches then
          optstr:=optstr+' -mllvm -wasm-use-legacy-eh=false'
        else
          optstr:=optstr+' -mllvm -wasm-use-legacy-eh=true';
        if ts_wasm_threads in current_settings.targetswitches then
          optstr:=optstr+' -matomics';
{$endif wasm32}
        { stack frame elimination }
        if not(cs_opt_stackframe in current_settings.optimizerswitches) then
          optstr:=optstr+' -fno-omit-frame-pointer'
        else
          optstr:=optstr+' -fomit-frame-pointer';
        { fast math }
        if cs_opt_fastmath in current_settings.optimizerswitches then
          optstr:=optstr+' -ffast-math';
        { smart linking }
        if cs_create_smart in current_settings.moduleswitches then
          optstr:=optstr+' -fdata-sections -ffunction-sections';
        { pic }
        if cs_create_pic in current_settings.moduleswitches then
          optstr:=optstr+' -fpic'
        else if not(target_info.system in systems_darwin) then
          optstr:=optstr+' -static'
        else
          optstr:=optstr+' -mdynamic-no-pic';

        { Use the same Apple SDK as the linker, including iOS cross builds. }
        if (target_info.system in systems_darwin) and (sysrootpath<>'') then
          optstr:=optstr+' -isysroot '+maybequoted(sysrootpath);

{$ifdef x86_64}
        { Architecture levels are -march values, not individual -m features. }
        case current_settings.fputype of
          fpu_x86_64_v1:
            optstr:=optstr+' -march=x86-64';
          fpu_x86_64_v2,fpu_x86_64_v3,fpu_x86_64_v4:
            optstr:=optstr+' -march='+fputypestrllvm[current_settings.fputype];
          else
{$endif x86_64}
            if fputypestrllvm[current_settings.fputype]<>'' then
              optstr:=optstr+' -m'+fputypestrllvm[current_settings.fputype];
{$ifdef x86_64}
        end;
{$endif x86_64}

        { restrict march to aarch64 for now to fix x86_64 compilation failure }
        if (cputypestr[current_settings.cputype]<>'')
           and (target_info.system in [system_aarch64_darwin, system_aarch64_linux]) then
          optstr:=optstr+' -march='+cputypestr[current_settings.cputype];

        if target_info.system=system_aarch64_switch then
          begin
            { Keep -Cp authoritative. -mcpu would replace the requested
              architecture; tuning alone does not change instruction support. }
            if (cputypestr[current_settings.cputype]='') or
               (cputypestr[current_settings.cputype]='ARMV8') then
              optstr:=optstr+' -march=armv8-a+crc+crypto'
            else
              optstr:=optstr+' -march='+lower(cputypestr[current_settings.cputype])+'+crc+crypto';
            optstr:=optstr+' -mtune=cortex-a57';
          end;

        if ([cs_sanitize_address]*current_settings.moduleswitches)<>[] then
          begin
            optstr:=optstr+' -fsanitize=';
            if cs_sanitize_address in current_settings.moduleswitches then
              begin
                optstr:=optstr+'address';
              end;
          end;

        replace(result,'$OPT',optstr);
        inc(fnextpass);
      end;


    function TLLVMClangAssember.DoAssemble: boolean;
      begin
        fnextpass:=0;
        result:=inherited;
      end;


    function TLLVMClangAssember.RerunAssembler: boolean;
      begin
        result:=
          (cs_lto in current_settings.moduleswitches) and
          (fnextpass<=1);
      end;


    function TLLVMClangAssember.DoPipe: boolean;
      begin
        result:=
          not(cs_lto in current_settings.moduleswitches) and
          inherited;
      end;


   const
     as_clang_llvm_info : tasminfo =
        (
          id     : as_clang_llvm;
          idtxt  : 'CLANG-LLVM';
          asmbin : 'clang';
          asmcmd: '-x ir $OPT -target $TRIPLET -c -o $OBJ $ASM $EXTRAOPT';
          supported_targets : [system_i386_win32,system_wasm32_wasip1,system_wasm32_wasip1threads,system_x86_64_win64,system_x86_64_linux,system_aarch64_linux,system_arm_linux,system_arm_android,system_x86_64_openbsd,system_x86_64_freebsd,system_aarch64_android,system_aarch64_switch];
          flags : [af_smartlink_sections,af_llvm];
          labelprefix : '.L';
          labelmaxlen : -1;
          comment : '; ';
          dollarsign: '$';
        );

     as_clang_llvm_darwin_info : tasminfo =
        (
          id     : as_clang_llvm_darwin;
          idtxt  : 'CLANG-LLVM-DARWIN';
          asmbin : 'clang';
          asmcmd: '-x ir $OPT -target $TRIPLET -c -o $OBJ $ASM $EXTRAOPT';
          supported_targets : systems_darwin;
          flags : [af_smartlink_sections,af_llvm];
          labelprefix : 'L';
          labelmaxlen : -1;
          comment : '; ';
          dollarsign: '$';
        );

begin
  RegisterAssembler(as_clang_llvm_info,TLLVMClangAssember);
  RegisterAssembler(as_clang_llvm_darwin_info,TLLVMClangAssember);
end.
