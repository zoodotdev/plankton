port module Messaging exposing (main)

import Generated as G
import Plankton


port report : List String -> Cmd msg


sample : G.Graph -> String
sample graph =
    let
        dispatch command =
            command graph |> Maybe.map (\handler -> handler "A") |> Maybe.withDefault "missing"

        publish revision =
            List.map (\listen -> listen revision) (G.p_changed graph)
    in
    String.join " " ([ dispatch G.p_save, dispatch G.p_undo ] ++ publish 7 ++ publish 7)


swap children graph =
    case Plankton.instance "plugins" graph of
        Nothing ->
            Err "Missing plugin slot"

        Just slot ->
            Plankton.replace slot children graph |> Result.mapError (always "Replacement failed")


run =
    Plankton.configure G.p_app Plankton.empty
        |> Result.mapError (always "Mount failed")
        |> Result.andThen
            (\mounted ->
                swap [] mounted
                    |> Result.andThen
                        (\removed ->
                            swap G.p_plugin removed
                                |> Result.andThen
                                    (\restored ->
                                        Plankton.configure [] restored
                                            |> Result.mapError (always "Unmount failed")
                                            |> Result.map (\empty -> List.map sample [ mounted, removed, restored, empty ])
                                    )
                        )
            )


main : Program () () Never
main =
    Platform.worker
        { init =
            \() ->
                case run of
                    Ok frames ->
                        ( (), report frames )

                    Err problem ->
                        ( (), report [ problem ] )
        , update = \msg _ -> never msg
        , subscriptions = \_ -> Sub.none
        }
