port module Bench exposing (main)

import Changes exposing (Entry(..), Rank(..), Splice, empty, execute)
import Dict

port run : (() -> msg) -> Sub msg
port checked : Bool -> Cmd msg


input i j =
    Input (4*i+j) (String.fromInt i) Normal Nothing


setup ( n, mode ) =
    let
        far = if mode == "near" then 1 else n - 1

        block i =
            Owner (String.fromInt i) [] :: List.map (\j -> input i j j) (List.range 0 3)

        edit j =
            let
                i = modBy 2 j * far
            in
            if mode == "grow" then
                Just [ Splice 1 0 [ input (n+j) 0 (100+j) ] ]
            else if mode == "shrink" then
                Just [ Splice 0 1 [] ]
            else if mode == "front" || mode == "middle" then
                Just [ Splice (if mode == "front" then 0 else 5*n//2) (modBy 2 j)
                    (if modBy 2 j == 0 then [ input 0 (4*n) (100+j) ] else []) ]
            else
                Just [ Splice (5*i+1) 1 [ input i 0 (100+j) ] ]

        mount = Splice 0 0 (List.concatMap block (List.range 0 (n-1)))
    in
    ( ( ( n, mode ), Tuple.first (execute empty (Just [ mount ])), List.map edit (List.range 0 127) ), Cmd.none )


update () (( ( n, mode ), start, log ) as model) =
    let
        end = List.foldl (\batch s -> Tuple.first (execute s batch)) start log
        far = if mode == "near" then 1 else n - 1
        original = Dict.get "0" end.facets == Just [0,1,2,3]
        expected =
            case mode of
                "grow" -> original && Dict.get (String.fromInt (n+127)) end.facets == Just [227]
                "shrink" -> Dict.get "0" end.facets == Nothing && Dict.get "25" end.facets == Just [2,3]
                "front" -> original
                "middle" -> original
                _ -> Dict.get "0" end.facets == Just [226,1,2,3]
                    && Dict.get (String.fromInt far) end.facets == Just [227,1,2,3]
        ok = end.revision == 129 && expected
            && Dict.get "0" start.facets == Just [0,1,2,3]
    in
    ( model, checked ok )


main : Program ( Int, String ) ( ( Int, String ), Changes.Cache Int, List (Maybe (List (Splice Int))) ) ()
main =
    Platform.worker { init = setup, update = update, subscriptions = always (run identity) }
