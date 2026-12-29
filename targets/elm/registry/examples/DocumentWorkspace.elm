port module DocumentWorkspace exposing (main)

import Dict
import Plankton exposing (Error(..), Extension(..), Factory(..), InstanceId, Registry)
import Platform


port report : { success : Bool, lines : List String } -> Cmd msg


main : Program () () Never
main =
    Platform.worker
        { init =
            \() ->
                case runWorkspace of
                    Ok lines ->
                        ( (), report { success = True, lines = lines } )

                    Err message ->
                        ( (), report { success = False, lines = [ message ] } )
        , update = \message _ -> never message
        , subscriptions = \_ -> Sub.none
        }


type State
    = Document String
    | Feature


type Contribution
    = Panel InstanceId (String -> String)


type alias Workspace =
    Registry State Contribution


document : Factory State Contribution
document =
    Factory
        { key = "document"
        , dependencies = []
        , create = \_ -> Ok { state = Document "# Sketch\nStart drawing.", children = [] }
        }


editor : Factory State Contribution
editor =
    documentFeature "editor" (\text -> "Editor: " ++ (List.head (headings text) |> Maybe.withDefault "Untitled"))


outline : Factory State Contribution
outline =
    documentFeature "outline" (\text -> "Outline: " ++ String.join ", " (headings text))


outlinePlugin : Factory State Contribution
outlinePlugin =
    Factory
        { key = "outline-plugin"
        , dependencies = []
        , create = \_ -> Ok { state = Feature, children = [ Mount outline ] }
        }


documentFeature : String -> (String -> String) -> Factory State Contribution
documentFeature key describe =
    Factory
        { key = key
        , dependencies = [ document ]
        , create =
            \dependencies ->
                Dict.get "document" dependencies
                    |> Result.fromMaybe "The document dependency is missing."
                    |> Result.map
                        (\id ->
                            { state = Feature
                            , children = [ Binding (Panel id describe) ]
                            }
                        )
        }


headings : String -> List String
headings text =
    String.lines text
        |> List.filter (String.startsWith "# ")
        |> List.map (String.dropLeft 2)


panels : Workspace -> List String
panels =
    Plankton.collect
        (\read (Panel id describe) ->
            case read id of
                Just (Document text) ->
                    Just (describe text)

                _ ->
                    Nothing
        )
        identity


runWorkspace : Result String (List String)
runWorkspace =
    let
        editedText =
            "# Assembly\n# Constraints\nKeep drawing."
    in
    Plankton.configure [ Mount editor, Mount outlinePlugin ] Plankton.empty
        |> Result.mapError describeError
        |> Result.andThen
            (\initial ->
                case ( Plankton.instance "document" initial, Plankton.instance "outline-plugin" initial ) of
                    ( Just documentId, Just pluginId ) ->
                        Plankton.replace pluginId [] initial
                            |> Result.andThen (Plankton.update documentId (\_ -> Document editedText))
                            |> Result.andThen
                                (\edited ->
                                    Plankton.replace pluginId [ Mount outline ] edited
                                        |> Result.map (\restored -> ( edited, restored ))
                                )
                            |> Result.mapError describeError
                            |> Result.andThen
                                (\( edited, restored ) ->
                                    if panels initial /= [ "Editor: Sketch", "Outline: Sketch" ] then
                                        Err "Expected both panels to show the initial document."

                                    else if panels edited /= [ "Editor: Assembly" ] || Plankton.instance "outline" edited /= Nothing then
                                        Err "Expected the outline to be unmounted while the editor still accepted edits."

                                    else if Plankton.instance "document" restored /= Just documentId || Plankton.get documentId restored /= Just (Document editedText) then
                                        Err "Expected the original document instance to retain the edits."

                                    else if panels restored /= [ "Editor: Assembly", "Outline: Assembly, Constraints" ] then
                                        Err "Expected the restored outline to show both new headings."

                                    else
                                        Ok
                                            [ "Initially: " ++ String.join " | " (panels initial)
                                            , "Outline disabled, document edited: " ++ String.join " | " (panels edited)
                                            , "Outline re-enabled: " ++ String.join " | " (panels restored)
                                            , "The shared document kept its identity and edits."
                                            ]
                                )

                    _ ->
                        Err "Expected the document and outline plugin to be mounted."
            )


describeError : Error -> String
describeError error =
    case error of
        Cycle key ->
            "Cycle involving " ++ key

        ConstructionFailed key message ->
            key ++ ": " ++ message

        InstanceMissing _ ->
            "The instance is no longer mounted."
