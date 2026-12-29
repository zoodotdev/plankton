module Host exposing (..)

import Plankton exposing (InstanceId)


type State
    = Document String
    | View InstanceId
    | Slot


type alias Panel =
    String


openDoc =
    Document "Sketch"


attach id =
    View id


panel label state read =
    case state of
        View id ->
            case read id of
                Just (Document title) ->
                    Just (label ++ ": " ++ title)

                _ ->
                    Nothing

        _ ->
            Nothing


page =
    panel "Editor"


headings =
    panel "Outline"


help _ =
    Just "Help"


paint _ panels =
    String.join " | " panels


-- These are descriptions of effects. The session chooses when to send them.
type alias Stop =
    () -> String


type alias Lease =
    Int -> ( String, Stop )


lease label _ =
    ( "+" ++ label, \() -> "-" ++ label )


connect state =
    case state of
        Document title ->
            lease title

        _ ->
            lease "unexpected document"


display _ =
    lease "view"


subscription _ =
    lease "watch"
