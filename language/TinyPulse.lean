import Profiles

namespace Plankton

def pulseProfile : Profile where
  name := "Tiny Pulse"
  storage := .resources .live
  ownership := .resident
  schedule := .refresh .quiet .failFast

end Plankton
