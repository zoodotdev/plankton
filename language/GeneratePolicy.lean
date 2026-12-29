import TypeScriptRuntime

def main : IO Unit :=
  IO.print (Plankton.TypeScript.policy "packages/plankton-lean/GeneratePolicy.lean. Run sh generate-policy.sh there.")
