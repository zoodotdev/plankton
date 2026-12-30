module Plankton.Tape exposing (Tape, credit, fromList, get, replace, values)

import Plankton.TapePolicy as TapePolicy


type Tree a
    = Leaf a
    | Fork (Tree a) (Tree a)


type Tape a
    = Cursor Int Int Int (List a) (List a)
    | Balanced Int (Tree a)


fromList : List a -> Tape a
fromList xs =
    Cursor (List.length xs) 0 0 [] xs


credit : Tape a -> Maybe Int
credit tape =
    case tape of
        Cursor _ _ k _ _ ->
            Just k

        Balanced _ _ ->
            Nothing


-- Consume the list once, returning the tail to the next subtree.
build : Int -> List a -> Maybe ( Tree a, List a )
build n xs =
    case xs of
        [] ->
            Nothing

        x :: rest ->
            if n == 1 then
                Just ( Leaf x, rest )

            else
                let
                    mid = n // 2
                in
                build mid xs
                    |> Maybe.andThen (\( l, tail ) ->
                        build (n - mid) tail
                            |> Maybe.map (\( r, remaining ) -> ( Fork l r, remaining ))
                    )


put : Int -> Int -> a -> Tree a -> Tree a
put n i x tree =
    case tree of
        Leaf _ ->
            Leaf x

        Fork l r ->
            let
                mid = n // 2
            in
            if i < mid then
                Fork (put mid i x l) r

            else
                Fork l (put (n - mid) (i - mid) x r)


seek : Int -> Int -> Int -> a -> Int -> List a -> List a -> Maybe (Tape a)
seek n k i x p left right =
    if i < p then
        case left of
            a :: rest ->
                seek n k i x (p - 1) rest (a :: right)

            [] ->
                Nothing

    else
        case right of
            a :: rest ->
                if i == p then
                    Just (Cursor n i k left (x :: rest))

                else
                    seek n k i x (p + 1) (a :: left) rest

            [] ->
                Nothing


replace : Int -> a -> Tape a -> Maybe (Tape a)
replace i x tape =
    case tape of
        Balanced n tree ->
            if i < 0 || i >= n then
                Nothing

            else
                Just (Balanced n (put n i x tree))

        Cursor n here prior left right ->
            if i < 0 || i >= n then
                Nothing

            else
                case TapePolicy.decide n here i prior of
                    Just k ->
                        seek n k i x here left right

                    Nothing ->
                        build n (values tape)
                            |> Maybe.map (\( tree, _ ) -> Balanced n (put n i x tree))


values : Tape a -> List a
values tape =
    case tape of
        Cursor _ _ _ left right ->
            List.reverse left ++ right

        Balanced _ tree ->
            let
                collect t acc =
                    case t of
                        Leaf x ->
                            x :: acc

                        Fork l r ->
                            collect l (collect r acc)
            in
            collect tree []


get : Int -> Tape a -> Maybe a
get i tape =
    case tape of
        Cursor _ here _ left right ->
            if i < here then
                List.head (List.drop (here - i - 1) left)
            else
                List.head (List.drop (i - here) right)

        Balanced n tree ->
            let
                at width offset t =
                    case t of
                        Leaf x -> Just x
                        Fork l r ->
                            let
                                mid = width // 2
                            in
                            if offset < mid then
                                at mid offset l
                            else
                                at (width - mid) (offset - mid) r
            in
            if i < 0 || i >= n then Nothing else at n i tree
