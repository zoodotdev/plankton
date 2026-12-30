module Plankton.Policy exposing (Resolution(..), effective, resolve, supply)

-- Generated from Plankton's Lean models.
import Dict
import Set


type Resolution a
    = Missing
    | Ready a
    | Conflict (List a)


resolve providers =
    case providers of
        [] ->
            Missing

        [ one ] ->
            Ready one

        _ ->
            Conflict providers


supply deps key constructor =
    Dict.get key deps
        |> Result.fromMaybe ("Missing dependency " ++ key)
        |> Result.map2 (<|) constructor


effective entries =
    let
        step ( _, ( _, key, source ) ) ( seen, kept ) =
            case key of
                Nothing ->
                    ( seen, source :: kept )

                Just name ->
                    if Set.member name seen then
                        ( seen, kept )

                    else
                        ( Set.insert name seen, source :: kept )
    in
    entries
        |> List.indexedMap Tuple.pair
        |> List.sortBy (\( index, ( rank, _, _ ) ) -> ( rank, index ))
        |> List.foldl step ( Set.empty, [] )
        |> Tuple.second
        |> List.reverse
        |> List.filterMap (\source -> source ())
