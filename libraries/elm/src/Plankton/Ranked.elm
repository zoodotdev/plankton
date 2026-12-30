module Plankton.Ranked exposing (Key, Tree, at, empty, set, size, values)


type alias Key =
    List Int


-- Height controls rotations. Size translates each evolving splice offset
-- into a stable key without traversing the rest of the sequence.
type Tree a
    = Empty
    | Node Int Int ( Key, a ) (Tree a) (Tree a)


empty : Tree a
empty =
    Empty


height tree =
    case tree of
        Empty -> 0
        Node h _ _ _ _ -> h


size tree =
    case tree of
        Empty -> 0
        Node _ n _ _ _ -> n


node x l r =
    Node (1 + max (height l) (height r)) (1 + size l + size r) x l r


balance x l r =
    if height l > height r + 1 then
        case l of
            Node _ _ a ll lr ->
                case lr of
                    Node _ _ b ml mr ->
                        if height lr > height ll then
                            node b (node a ll ml) (node x mr r)

                        else
                            node a ll (node x lr r)

                    Empty ->
                        node a ll (node x lr r)

            Empty ->
                node x l r

    else if height r > height l + 1 then
        case r of
            Node _ _ a rl rr ->
                case rl of
                    Node _ _ b ml mr ->
                        if height rl > height rr then
                            node b (node x l ml) (node a mr rr)

                        else
                            node a (node x l rl) rr

                    Empty ->
                        node a (node x l rl) rr

            Empty ->
                node x l r

    else
        node x l r


at : Int -> Tree a -> Maybe ( Key, a )
at i tree =
    case tree of
        Empty ->
            Nothing

        Node _ _ x l r ->
            case compare i (size l) of
                LT -> at i l
                EQ -> Just x
                GT -> at (i - size l - 1) r


set : Key -> Maybe a -> Tree a -> Tree a
set key value tree =
    case tree of
        Empty ->
            case value of
                Nothing -> Empty
                Just v -> node ( key, v ) Empty Empty

        Node _ _ (( k, _ ) as x) l r ->
            case compare key k of
                LT -> balance x (set key value l) r
                GT -> balance x l (set key value r)
                EQ ->
                    case value of
                        Just v ->
                            node ( key, v ) l r

                        Nothing ->
                            case at 0 r of
                                Nothing -> l
                                Just (( next, _ ) as successor) ->
                                    balance successor l (set next Nothing r)


values : Tree a -> List a
values tree =
    let
        collect t acc =
            case t of
                Empty -> acc
                Node _ _ ( _, v ) l r -> collect l (v :: collect r acc)
    in
    collect tree []
