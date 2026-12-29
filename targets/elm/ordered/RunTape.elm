port module RunTape exposing (main)

import Batches
import Cases
import Changes exposing (Entry(..))
import Dict
import Ranked
import Tape


port report : List String -> Cmd msg


run : List Int -> List String
run input =
    case input of
        [] ->
            []

        n :: indices ->
            let
                start = Tape.fromList (List.range 0 (n - 1))

                step ( j, i ) ( current, versions ) =
                    case Tape.replace i (1000 + j) current of
                        Nothing ->
                            ( current, [] )

                        Just next ->
                            ( next, next :: versions )

                fork v =
                    case Tape.replace 0 2000 v of
                        Just branch ->
                            [ v, branch ]

                        Nothing ->
                            [ v ]

                render v =
                    case ( Tape.replace n 0 v, Tape.replace -1 0 v ) of
                        ( Nothing, Nothing ) ->
                            (Tape.credit v |> Maybe.map String.fromInt |> Maybe.withDefault "tree")
                                ++ ":" ++ String.join "," (List.map String.fromInt (Tape.values v))

                        _ ->
                            "invalid index accepted"
            in
            List.indexedMap Tuple.pair indices
                |> List.foldl step ( start, [ start ] )
                |> Tuple.second
                |> List.reverse
                |> List.concatMap fork
                |> List.map render


transactions : List String
transactions =
    let
        csv ns =
            String.join "," (List.map String.fromInt ns)

        handle entry =
            case entry of
                Owner _ _ -> Nothing
                Input i _ _ _ _ -> Just i

        step batch ( old, out ) =
            let
                result = Changes.execute old batch
            in
            ( Tuple.first result, result :: out )

        render ( next, work ) =
            let

                read k = csv (Maybe.withDefault [] (Dict.get k next.facets))

                births = List.map (\k -> Maybe.withDefault 0 (Dict.get k next.births)) [ "x", "y", "z" ]

                keys =
                    List.range 0 (Ranked.size next.tape - 1)
                        |> List.filterMap (\i -> Ranked.at i next.tape)
                        |> List.map (Tuple.first >> csv)
                        |> String.join "/"

                line = String.join "|"
                    [ String.fromInt next.revision, String.join "," work.facets, String.join "," work.owners
                    , read "a", read "b", csv births, csv (List.filterMap handle (Ranked.values next.tape)), keys
                    ]
            in
            line
    in
    case Batches.batches of
        [] -> []
        probe :: log ->
            List.foldl step ( Changes.empty, [] ) log
                |> Tuple.second
                |> List.reverse
                |> List.concatMap (\v -> [ render v, render (Changes.execute (Tuple.first v) probe) ])


main : Program () () Never
main =
    Platform.worker
        { init = \() -> ( (), report (List.concatMap run Cases.cases ++ transactions) )
        , update = \msg _ -> never msg
        , subscriptions = \_ -> Sub.none
        }
