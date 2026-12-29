port module DocumentWorkspace exposing (main)

import Generated as G
import Host exposing (State(..))
import Plankton exposing (InstanceId)
import Runtime exposing (Resolution(..))


port report : { success : Bool, lines : List String } -> Cmd msg


main : Program () () Never
main =
    Platform.worker
        { init =
            \() ->
                case run of
                    Ok frames ->
                        ( (), report { success = True, lines = frames } )

                    Err problem ->
                        ( (), report { success = False, lines = [ problem ] } )
        , update = \msg _ -> never msg
        , subscriptions = \_ -> Sub.none
        }


type alias Session =
    { graph : G.Graph, document : InstanceId, sidebar : InstanceId, frames : List String }


-- The host samples the mounted editor after each successful publication.
publish : Session -> G.Graph -> Result String Session
publish session graph =
    if G.p_editing graph /= Ready session.document || Plankton.instance "sidebar" graph /= Just session.sidebar then
        Err "Document or sidebar lifetime changed"

    else
        G.watch_editor graph
            |> Result.fromMaybe "Editor is no longer mounted"
            |> Result.map (\frame -> { session | graph = graph, frames = frame :: session.frames })


begin graph =
    case ( G.p_editing graph, Plankton.instance "sidebar" graph ) of
        ( Ready document, Just sidebar ) ->
            publish { graph = graph, document = document, sidebar = sidebar, frames = [] } graph

        _ ->
            Err "Expected a single editing provider and a mounted sidebar"


swap children session =
    Plankton.replace session.sidebar children session.graph
        |> Result.mapError (always "Sidebar replacement failed")
        |> Result.andThen (publish session)


edit session =
    if Plankton.instance "outline" session.graph /= Nothing then
        Err "Outline survived removal"

    else
        Plankton.update session.document (always (Document "Assembly")) session.graph
            |> Result.mapError (always "Document update failed")
            |> Result.andThen (publish session)


finish session =
    Plankton.configure [] session.graph
        |> Result.mapError (always "Unmount failed")
        |> Result.andThen
            (\graph ->
                if G.watch_editor graph == Nothing && G.p_editing graph == Missing then
                    Ok (List.reverse session.frames)

                else
                    Err "Editor or document survived unmount"
            )


run =
    Plankton.configure G.p_app Plankton.empty
        |> Result.mapError (always "Mount failed")
        |> Result.andThen begin
        |> Result.andThen (swap G.p_quiet)
        |> Result.andThen edit
        |> Result.andThen (swap G.p_loud)
        |> Result.andThen finish
