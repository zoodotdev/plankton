port module Main exposing (main)

import Plankton exposing (Extension(..), Factory(..))
import Plankton.Lifecycle as Lifecycle
import Plankton.Policy as Policy
import Platform


port report : List String -> Cmd msg


type alias Notice =
    ( Int, Maybe String, () -> Maybe String )


grid =
    Lifecycle.resource "grid" "Microgrid connected" "Microgrid disconnected"


feed =
    Lifecycle.resourceWith "solar" [ grid ] "Solar feed connected" "Solar feed disconnected"


board : String -> Int -> String -> Extension (Lifecycle.State () String) Notice
board key rank message =
    Mount
        (Factory
            { key = key
            , dependencies = [ feed ]
            , create =
                \_ ->
                    Ok
                        { state = Lifecycle.Local ()
                        , children = [ Binding ( rank, Just "marquee", \() -> Just message ) ]
                        }
            }
        )


courtyard =
    board "courtyard" 1 "Seed swap in the courtyard"


bikeCoop =
    board "bikes" 0 "Surplus solar! Charge your bike for free"


publish roots ( current, log ) =
    Lifecycle.configure roots current
        |> Result.map
            (\( next, effects ) ->
                let
                    notices =
                        Plankton.collect (\_ notice -> Just notice) Policy.effective next
                in
                ( next, log ++ effects ++ notices )
            )


day =
    [ [ courtyard ], [ courtyard, bikeCoop ], [ courtyard ], [] ]
        |> List.foldl (\roots -> Result.andThen (publish roots)) (Ok ( Plankton.empty, [] ))


main : Program () () Never
main =
    Platform.worker
        { init =
            \() ->
                case day of
                    Ok ( _, messages ) ->
                        ( (), report messages )

                    Err _ ->
                        ( (), report [ "Configuration failed" ] )
        , update = \message _ -> never message
        , subscriptions = \_ -> Sub.none
        }
