module Plankton exposing
    ( Error(..)
    , Extension(..)
    , Factory(..)
    , InstanceId
    , Registry
    , collect
    , configure
    , empty
    , get
    , instance
    , replace
    , update
    )

import Dict exposing (Dict)
import Set exposing (Set)


type Extension state contribution
    = Binding contribution
    | Mount (Factory state contribution)


{-| A stable key names one factory definition. Dependencies are acquired before
construction and are available by key.
-}
type Factory state contribution
    = Factory
        { key : String
        , dependencies : List (Factory state contribution)
        , create :
            Dict String InstanceId
            ->
                Result
                    String
                    { state : state
                    , children : List (Extension state contribution)
                    }
        }


{-| Identifies one mount of a factory within a registry's history.
-}
type InstanceId
    = InstanceId String Int


type Error
    = Cycle String
    | ConstructionFailed String String
    | InstanceMissing InstanceId


type alias Mounted state contribution =
    { id : InstanceId
    , factory : Factory state contribution
    , state : state
    , children : List (Extension state contribution)
    }


{-| The published graph. Reconciliation builds a new graph and returns it only
on success. A retained factory keeps its state and children.
-}
type Registry state contribution
    = Registry
        { roots : List (Extension state contribution)
        , mounted : Dict String (Mounted state contribution)
        , contributions : List contribution
        , nextId : Int
        }


empty : Registry state contribution
empty =
    Registry { roots = [], mounted = Dict.empty, contributions = [], nextId = 0 }


instance : String -> Registry state contribution -> Maybe InstanceId
instance key (Registry registry) =
    Dict.get key registry.mounted |> Maybe.map .id


get : InstanceId -> Registry state contribution -> Maybe state
get id (Registry registry) =
    find id registry.mounted |> Maybe.map .state


update : InstanceId -> (state -> state) -> Registry state contribution -> Result Error (Registry state contribution)
update ((InstanceId key _) as id) change (Registry registry) =
    find id registry.mounted
        |> Result.fromMaybe (InstanceMissing id)
        |> Result.map
            (\mounted ->
                Registry { registry | mounted = Dict.insert key { mounted | state = change mounted.state } registry.mounted }
            )


{-| A Facet projects its own inputs from the ordered contributions and combines
them. Sources can read current state through the supplied instance lookup.
-}
collect :
    ((InstanceId -> Maybe state) -> contribution -> Maybe input)
    -> (List input -> output)
    -> Registry state contribution
    -> output
collect project combine ((Registry registry) as current) =
    registry.contributions
        |> List.filterMap (project (\id -> get id current))
        |> combine


find : InstanceId -> Dict String (Mounted state contribution) -> Maybe (Mounted state contribution)
find ((InstanceId key _) as id) mounted =
    case Dict.get key mounted of
        Just candidate ->
            if candidate.id == id then
                Just candidate

            else
                Nothing

        Nothing ->
            Nothing


type alias Draft state contribution =
    { mounted : Dict String (Mounted state contribution)
    , reversedContributions : List contribution
    , nextId : Int
    }


construct ((Factory definition) as factory) draft =
    let
        dependencyIds =
            definition.dependencies
                |> List.filterMap
                    (\(Factory dependency) ->
                        Dict.get dependency.key draft.mounted
                            |> Maybe.map (\mounted -> ( dependency.key, mounted.id ))
                    )
                |> Dict.fromList
    in
    definition.create dependencyIds
        |> Result.mapError (ConstructionFailed definition.key)
        |> Result.map
            (\created ->
                let
                    mounted =
                        { id = InstanceId definition.key draft.nextId
                        , factory = factory
                        , state = created.state
                        , children = created.children
                        }
                in
                ( mounted
                , { draft
                    | mounted = Dict.insert definition.key mounted draft.mounted
                    , nextId = draft.nextId + 1
                  }
                )
            )
