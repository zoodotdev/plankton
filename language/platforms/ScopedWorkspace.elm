port module ScopedWorkspace exposing (main)

import Host
import Scoped as G


port report : { success : Bool, lines : List String } -> Cmd msg


main : Program (List (List (List Int))) () Never
main =
    Platform.worker
        { init =
            \cases ->
                case run cases of
                    Ok lines ->
                        ( (), report { success = True, lines = lines } )

                    Err reason ->
                        ( (), report { success = False, lines = [ reason ] } )
        , update = \msg _ -> never msg
        , subscriptions = \_ -> Sub.none
        }


run cases =
    G.configure G.p_app G.empty
        |> Result.mapError (always "Mount failed")
        |> Result.andThen
            (\( original, first ) ->
                G.replace "sidebar" [] original first
                    |> Result.andThen
                        (\( quiet, second ) ->
                            G.update "paper" (Host.Document "Assembly") quiet second
                                |> Result.andThen
                                    (\( renamed, ready ) ->
                                        if List.length cases == 7776 && List.all (matches ready quiet renamed) cases then
                                            Ok (demo ready original quiet renamed)

                                        else
                                            Err "Shared history mismatch"
                                    )
                        )
            )


demo ready original quiet renamed =
    let
        step ( view, graph ) ( state, events ) =
            let
                ( next, more ) =
                    G.publish view graph state
            in
            ( next, events ++ more )

        ( last, lines ) =
            [ ( 0, Just original ), ( 1, Just quiet ), ( 1, Just renamed ), ( 0, Nothing ), ( 1, Just quiet ) ]
                |> List.foldl step ( ready, [] )
    in
    lines ++ Tuple.second (G.close last)


matches ready quiet renamed steps =
    let
        title index =
            if index == 1 then
                "Sketch"

            else
                "Assembly"

        expected sign index =
            if index == 0 then
                []

            else
                [ sign ++ title index ]

        step row ( state, ok ) =
            case row of
                [ view, index, start, stop ] ->
                    let
                        target =
                            if index == 1 then
                                Just quiet

                            else if index == 2 then
                                Just renamed

                            else
                                Nothing

                        ( next, events ) =
                            G.publish view target state

                        documents =
                            List.filter (\x -> List.member x [ "+Sketch", "-Sketch", "+Assembly", "-Assembly" ]) events
                    in
                    ( next, ok && documents == (expected "+" start ++ expected "-" stop) )

                _ ->
                    ( state, False )

        ( final, valid ) =
            List.foldl step ( ready, True ) steps
    in
    valid && List.isEmpty (Tuple.second (G.close final))
