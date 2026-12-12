// Dumps one TSV row per function: address, size, instruction count, name, source, flags, refs.
// @category EQ
import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.*;
import ghidra.program.model.address.*;
import ghidra.program.model.symbol.*;
import java.io.*;
import java.util.*;
public class ExportInventory extends GhidraScript {
  public void run() throws Exception {
    String out = getScriptArgs()[0];
    Listing l = currentProgram.getListing();
    try (PrintWriter f = new PrintWriter(new FileWriter(out + "/" + currentProgram.getName() + ".functions.tsv"))) {
      f.println("addr\tbytes\tinsns\tname\tsource\tlibrary\tthunk\tcallers\tcallees\tfpu\tmmx_sse\tindirect_jumps");
      for (Function fn : l.getFunctions(true)) {
        AddressSetView b = fn.getBody();
        int n = 0, fpu = 0, simd = 0, ij = 0;
        for (Instruction i : l.getInstructions(b, true)) {
          n++;
          String m = i.getMnemonicString();
          if (m.startsWith("F") && !m.startsWith("FEMMS")) fpu++;
          if (m.equals("EMMS") || m.equals("FEMMS") || m.equals("MOVQ") || m.equals("MOVD") || m.startsWith("PF") || m.startsWith("PUNPCK") || m.endsWith("PS") || (m.endsWith("SS") && !m.equals("SS"))) simd++;
          if (i.getFlowType().isJump() && i.getFlowType().isComputed()) ij++;
        }
        boolean lib = false;
        for (Bookmark bm : currentProgram.getBookmarkManager().getBookmarks(fn.getEntryPoint()))
          if (bm.getCategory().contains("Function ID") ) lib = true;
        f.println(fn.getEntryPoint() + "\t" + b.getNumAddresses() + "\t" + n + "\t" + fn.getName() + "\t" + fn.getSymbol().getSource() + "\t" + lib + "\t" + fn.isThunk()
          + "\t" + fn.getCallingFunctions(monitor).size() + "\t" + fn.getCalledFunctions(monitor).size() + "\t" + fpu + "\t" + simd + "\t" + ij);
      }
    }
    long text = 0, insb = 0, funb = 0;
    for (ghidra.program.model.mem.MemoryBlock mb : currentProgram.getMemory().getBlocks()) {
      if (!mb.isExecute()) continue;
      AddressSet s = new AddressSet(mb.getStart(), mb.getEnd());
      text += mb.getSize();
      for (Instruction i : l.getInstructions(s, true)) insb += i.getLength();
    }
    println("SUMMARY " + currentProgram.getName() + " text=" + text + " disassembled=" + insb + " functions=" + currentProgram.getFunctionManager().getFunctionCount());
  }
}
