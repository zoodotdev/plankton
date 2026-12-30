port module Main exposing (main)

import Plankton exposing (Extension(..))
import Plankton.Policy as Policy
import Platform


port report : List String -> Cmd msg


type alias Panel =
    ( Int, Maybe String, () -> Maybe String )


help : Extension () Panel
help =
    Binding ( 1, Just "sidebar", \() -> Just "Help" )


outline : Extension () Panel
outline =
    Binding ( 0, Just "sidebar", \() -> Just "Outline" )


showPanels extensions ( registry, titles ) =
    Plankton.configure extensions registry
        |> Result.map
            (\next ->
                let
                    selected =
                        Plankton.collect (\_ panel -> Just panel) Policy.effective next
                in
                ( next, titles ++ [ String.join ", " selected ] )
            )


main : Program () () Never
main =
    Platform.worker
        { init =
            \() ->
                case List.foldl (Result.andThen << showPanels) (Ok ( Plankton.empty, [] )) [ [ help ], [ help, outline ], [ help ] ] of
                    Ok ( _, titles ) ->
                        ( (), report titles )

                    Err _ ->
                        ( (), report [ "Configuration failed" ] )
        , update = \message _ -> never message
        , subscriptions = \_ -> Sub.none
        }
