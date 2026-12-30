use std::rc::Rc;
include!("policy.rs");

type Stack<T> = Option<Rc<Cell<T>>>;
struct Cell<T>(Rc<T>, Stack<T>);
// Release unshared tails iteratively, including after a long seek.
impl<T> Drop for Cell<T> {
    fn drop(&mut self) {
        let mut rest = self.1.take();
        while let Some(cell) = rest.and_then(Rc::into_inner) {
            let mut cell = cell;
            rest = cell.1.take();
        }
    }
}

fn push<T>(x: Rc<T>, tail: Stack<T>) -> Stack<T> {
    Some(Rc::new(Cell(x, tail)))
}

enum Tree<T> {
    Leaf(Rc<T>),
    Fork(Rc<Tree<T>>, Rc<Tree<T>>),
}
use Tree::*;
impl<T> Tree<T> {
    fn build(xs: &[Rc<T>]) -> Rc<Self> {
        if xs.len() == 1 {
            return Rc::new(Leaf(xs[0].clone()));
        }
        let (l, r) = xs.split_at(xs.len() / 2);
        Rc::new(Fork(Self::build(l), Self::build(r)))
    }
    fn put(&self, n: usize, i: usize, x: Rc<T>) -> Rc<Self> {
        let m = n / 2;
        Rc::new(match self {
            Leaf(_) => Leaf(x),
            Fork(l, r) if i < m => Fork(l.put(m, i, x), r.clone()),
            Fork(l, r) => Fork(l.clone(), r.put(n - m, i - m, x)),
        })
    }
    fn collect(&self, out: &mut Vec<Rc<T>>) {
        match self {
            Leaf(x) => out.push(x.clone()),
            Fork(l, r) => {
                l.collect(out);
                r.collect(out)
            }
        }
    }
}

enum Position<T> {
    Cursor {
        here: usize,
        credit: usize,
        left: Stack<T>,
        right: Stack<T>,
    },
    Balanced(Rc<Tree<T>>),
}
use Position::*;

/// Versions share the untouched stack tails or sibling subtrees.
pub struct Tape<T>(usize, Position<T>);
impl<T> Tape<T> {
    pub fn new(xs: Vec<T>) -> Self {
        let n = xs.len();
        let right = xs.into_iter().rev().fold(None, |s, x| push(Rc::new(x), s));
        Self(
            n,
            Cursor {
                here: 0,
                credit: 0,
                left: None,
                right,
            },
        )
    }
    pub fn credit(&self) -> Option<usize> {
        match &self.1 {
            Cursor { credit, .. } => Some(*credit),
            Balanced(_) => None,
        }
    }
    pub fn get(&self, mut i: usize) -> Option<&T> {
        if i >= self.0 {
            return None;
        }
        match &self.1 {
            Cursor {
                here, left, right, ..
            } => {
                let (mut stack, steps) = if i < *here {
                    (left, here - i - 1)
                } else {
                    (right, i - here)
                };
                for _ in 0..steps {
                    stack = &stack.as_ref()?.1;
                }
                Some(stack.as_ref()?.0.as_ref())
            }
            Balanced(t) => {
                let mut n = self.0;
                let mut tree = t.as_ref();
                loop {
                    match tree {
                        Leaf(x) => return Some(x.as_ref()),
                        Fork(l, r) => {
                            let m = n / 2;
                            if i < m {
                                tree = l;
                                n = m
                            } else {
                                tree = r;
                                n -= m;
                                i -= m
                            }
                        }
                    }
                }
            }
        }
    }
    pub fn replace(&self, i: usize, value: T) -> Option<Self> {
        let n = self.0;
        if i >= n {
            return None;
        }
        let x = Rc::new(value);
        let pos = match &self.1 {
            Balanced(t) => Balanced(t.put(n, i, x)),
            Cursor {
                here,
                credit,
                left,
                right,
            } => match decide(n, *here, i, *credit) {
                None => Balanced(Tree::build(&self.values()).put(n, i, x)),
                Some(credit) => {
                    let (mut l, mut r) = (left.clone(), right.clone());
                    for _ in i..*here {
                        let a = l.unwrap();
                        r = push(a.0.clone(), r);
                        l = a.1.clone();
                    }
                    for _ in *here..i {
                        let a = r.unwrap();
                        l = push(a.0.clone(), l);
                        r = a.1.clone();
                    }
                    Cursor {
                        here: i,
                        credit,
                        left: l,
                        right: push(x, r.unwrap().1.clone()),
                    }
                }
            },
        };
        Some(Self(n, pos))
    }
    pub fn values(&self) -> Vec<Rc<T>> {
        let mut out = Vec::with_capacity(self.0);
        match &self.1 {
            Balanced(t) => t.collect(&mut out),
            Cursor { left, right, .. } => {
                for (index, side) in [left, right].into_iter().enumerate() {
                    let mut s = side;
                    while let Some(a) = s {
                        out.push(a.0.clone());
                        s = &a.1
                    }
                    if index == 0 {
                        out.reverse()
                    }
                }
            }
        }
        out
    }
}
