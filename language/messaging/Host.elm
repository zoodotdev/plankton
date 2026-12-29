module Host exposing (Command, Listener, State(..), audit, cloudSave, localSave, refresh, revert)


type State
    = Slot


type alias Command =
    String -> String


type alias Listener =
    Int -> String


localSave _ =
    Just (\doc -> "local-" ++ doc)


cloudSave _ =
    Just (\doc -> "cloud-" ++ doc)


revert _ =
    Just (\doc -> "undo-" ++ doc)


audit _ =
    Just (\revision -> "audit-" ++ String.fromInt revision)


refresh _ =
    Just (\revision -> "refresh-" ++ String.fromInt revision)
