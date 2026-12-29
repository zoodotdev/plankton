import RuntimeIR

namespace Plankton.RuntimeIR

def Storage.initial : Storage → String
  | .table k v => s!"new Map<{k},{v}>()"
  | .weakTable k v => s!"new WeakMap<{k},{v}>()"
  | .members k => s!"new Set<{k}>()"
  | .buffer v => s!"new Array<{v}>()"

private def loopBody (i : Iteration) (body : String) :=
  match i with
  | .each x src => "for(const " ++ x ++ " of " ++ src ++ "){" ++ body ++ "}"
  | .indexed x n src => src ++ ".forEach((" ++ x ++ "," ++ n ++ ")=>{" ++ body ++ "});"
  | .reverseKeys x src => "for(const " ++ x ++ " of [..." ++ src ++ ".keys()].reverse()){" ++ body ++ "}"

def Code.ts : Code → String
  | .skip => ""
  | .seq a .skip => a.ts
  | .seq a b => a.ts ++ "\n" ++ b.ts
  | .alloc n (.buffer v) => s!"const {n}: {v}[] = [];"
  | .alloc n k => s!"const {n} = {k.initial};"
  | .declare n t => s!"let {n}: {t};"
  | .bind n x => s!"const {n} = {x};"
  | .assign n x => s!"{n} = {x};"
  | .put t k v => s!"{t}.set({k},{v});"
  | .insert s k => s!"{s}.add({k});"
  | .erase s k => s!"{s}.delete({k});"
  | .append s v => s!"{s}.push({v});"
  | .loop i body => loopBody i body.ts
  | .branch t yes no => "if(" ++ t ++ "){" ++ yes.ts ++ "}" ++
      (match no with
      | .skip => ""
      | .branch .. => "else " ++ no.ts
      | _ => "else{" ++ no.ts ++ "}")
  | .effect (.invoke x) => x ++ ";"
  | .effect (.waitFor x) => "await " ++ x ++ ";"
  | .effect (.returnAfter x) => "return await " ++ x ++ ";"
  | .handle body failed => "try{" ++ body.ts ++ "}catch(error){" ++ failed.ts ++ "}"
  | .ensure body cleanup => "try{" ++ body.ts ++ "}finally{" ++ cleanup.ts ++ "}"
  | .raise x => "throw " ++ x ++ ";"
  | .exit x => "return " ++ x ++ ";"
  | .procedure n args body => "function " ++ n ++ "(" ++ args ++ "):void{" ++ body.ts ++ "}"

end Plankton.RuntimeIR
