"""Re-run the pipeline sweep (same seed/cases) with plume_patched.py, output to review/sweep (never to data/sweep)."""
import importlib.util, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, "/mnt/project-files/co-app/pipeline")
spec = importlib.util.spec_from_file_location("plume", os.path.join(HERE, "plume_patched.py"))
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); sys.modules["plume"] = m
extra = json.loads(os.environ.get("PLUME_PARAMS", "{}"))
m.DEFAULTS.update(extra)
import sweep
sweep.OUT_DIR = os.path.join(HERE, "sweep")
if __name__ == "__main__":
    sweep.main()
