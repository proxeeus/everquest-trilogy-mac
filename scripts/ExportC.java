// Decompiles every function to one C file per module.
// @category EQ
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.app.decompiler.parallel.*;
import ghidra.program.model.listing.*;
import ghidra.util.task.TaskMonitor;
import java.io.*;
import java.util.*;
public class ExportC extends GhidraScript {
  public void run() throws Exception {
    String out = getScriptArgs()[0] + "/" + currentProgram.getName() + ".c";
    DecompilerCallback<String[]> cb = new DecompilerCallback<String[]>(currentProgram, i -> i.toggleCCode(true)) {
      public String[] process(DecompileResults r, TaskMonitor m) {
        Function f = r.getFunction();
        String c = r.getDecompiledFunction() != null ? r.getDecompiledFunction().getC() : "/* FAILED: " + r.getErrorMessage() + " */\n";
        return new String[]{ f.getEntryPoint().toString(), c };
      }
    };
    cb.setTimeout(120);
    List<Function> fs = new ArrayList<>();
    for (Function f : currentProgram.getFunctionManager().getFunctions(true)) if (!f.isThunk()) fs.add(f);
    List<String[]> rs = ParallelDecompiler.decompileFunctions(cb, fs, monitor); cb.dispose();
    rs.removeIf(Objects::isNull); rs.sort(Comparator.comparing(a -> a[0]));
    try (PrintWriter w = new PrintWriter(out)) { for (String[] r : rs) w.print("//@ " + r[0] + "\n" + r[1]); }
    println("EXPORTED " + rs.size() + " of " + fs.size());
  }
}
