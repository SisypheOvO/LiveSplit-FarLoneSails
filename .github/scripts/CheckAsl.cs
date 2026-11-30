using System;
using System.IO;
using System.Reflection;

internal static class CheckAsl
{
    private static string _lsDir;

    private static Assembly Resolve(object sender, ResolveEventArgs args)
    {
        string simple = new AssemblyName(args.Name).Name + ".dll";
        string[] dirs = new string[]
        {
            _lsDir,
            Path.Combine(_lsDir, "Components"),
            Path.Combine(_lsDir, "x64")
        };
        foreach (string dir in dirs)
        {
            if (string.IsNullOrEmpty(dir)) continue;
            string candidate = Path.Combine(dir, simple);
            if (File.Exists(candidate))
            {
                return Assembly.LoadFrom(candidate);
            }
        }
        return null;
    }

    private static int Main(string[] argv)
    {
        if (argv.Length < 1)
        {
            Console.Error.WriteLine("Usage: CheckAsl.exe <asl-path> [livesplit-dir]");
            return 2;
        }

        string aslPath = Path.GetFullPath(argv[0]);
        _lsDir = argv.Length > 1 ? Path.GetFullPath(argv[1]) : AppDomain.CurrentDomain.BaseDirectory;

        if (!File.Exists(aslPath))
        {
            Console.Error.WriteLine("ASL file not found: " + aslPath);
            return 2;
        }

        AppDomain.CurrentDomain.AssemblyResolve += Resolve;

        string compPath = Path.Combine(_lsDir, "LiveSplit.ScriptableAutoSplit.dll");
        if (!File.Exists(compPath))
        {
            compPath = Path.Combine(_lsDir, "Components", "LiveSplit.ScriptableAutoSplit.dll");
        }
        if (!File.Exists(compPath))
        {
            Console.Error.WriteLine("Missing LiveSplit.ScriptableAutoSplit.dll under: " + _lsDir);
            return 2;
        }

        try
        {
            Assembly asm = Assembly.LoadFrom(compPath);
            Type parserType = asm.GetType("LiveSplit.ASL.ASLParser");
            if (parserType == null)
            {
                Console.Error.WriteLine("ASLParser type not found");
                return 2;
            }

            string code = File.ReadAllText(aslPath);
            object script = parserType
                .GetMethod("Parse", BindingFlags.Public | BindingFlags.Static)
                .Invoke(null, new object[] { code });

            Console.WriteLine("parse OK: " + aslPath);

            Type scriptType = script.GetType();
            FieldInfo methodsField = scriptType.GetField("_methods", BindingFlags.NonPublic | BindingFlags.Instance);
            object methods = methodsField != null ? methodsField.GetValue(script) : null;
            if (methods == null)
            {
                Console.Error.WriteLine("Could not inspect compiled ASL methods");
                return 2;
            }

            Array list = (Array)methods.GetType().GetMethod("GetMethods").Invoke(methods, null);
            int compiled = 0;
            int failed = 0;

            if (list != null)
            {
                foreach (object m in list)
                {
                    if (m == null) continue;
                    bool isEmpty = (bool)m.GetType().GetProperty("IsEmpty").GetValue(m, null);
                    if (isEmpty) continue;

                    string name = (string)m.GetType().GetProperty("Name").GetValue(m, null);
                    Module module = (Module)m.GetType().GetProperty("Module").GetValue(m, null);
                    if (module == null)
                    {
                        Console.Error.WriteLine("  compile FAILED in " + name);
                        failed++;
                    }
                    else
                    {
                        Console.WriteLine("  compile OK   " + name);
                        compiled++;
                    }
                }
            }

            Console.WriteLine(string.Format("methods compiled: {0}, failed: {1}", compiled, failed));
            return (compiled > 0 && failed == 0) ? 0 : 1;
        }
        catch (TargetInvocationException tie)
        {
            Console.Error.WriteLine("ASL CHECK FAILED:");
            Exception ex = tie.InnerException ?? tie;
            for (int depth = 0; ex != null && depth < 6; depth++, ex = ex.InnerException)
            {
                Console.Error.WriteLine(new string(' ', depth * 2) + ex.GetType().Name + ": " + ex.Message);
            }
            return 1;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("ASL CHECK FAILED: " + ex);
            return 1;
        }
    }
}
