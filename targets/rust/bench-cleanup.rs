use plankton_rust::{Dependencies, Factory, Instance, Registry, slot};
use std::{cell::Cell, rc::Rc, time::Instant};

fn main() {
    let args: Vec<usize> = std::env::args()
        .skip(1)
        .map(|s| s.parse().unwrap())
        .collect();
    let (size, changed) = (args[0], args[1]);
    futures_lite::future::block_on(async {
        let starts = Rc::new(Cell::new(0usize));
        let stops = Rc::new(Cell::new(0usize));
        let leaf = || {
            let (starts, stops) = (starts.clone(), stops.clone());
            Factory::new(Dependencies::none(), move |(), _| {
                let (starts, stops) = (starts.clone(), stops.clone());
                Ok(Instance::new(()).on_start_with_cleanup(move || {
                    starts.set(starts.get() + 1);
                    Ok(move || {
                        stops.set(stops.get() + 1);
                        Ok(())
                    })
                }))
            })
        };
        let children = |count| (0..count).map(|_| leaf().into()).collect::<Vec<_>>();
        let (left, right) = (children(changed), children(changed));
        let owner = slot(left.clone());
        let mut roots = children(size - changed - 1);
        roots.insert(roots.len() / 2, owner.clone().into());
        let mut app = Registry::new();
        app.configure(roots).await.unwrap();
        let mut samples = Vec::new();
        for i in 0..40 {
            let next = if i % 2 == 0 {
                right.clone()
            } else {
                left.clone()
            };
            let start = Instant::now();
            app.replace(&owner, next).await.unwrap();
            if i >= 8 {
                samples.push(start.elapsed().as_secs_f64() * 1e6);
            }
        }
        app.dispose().await.unwrap();
        assert_eq!(starts.get(), size - 1 + 40 * changed);
        assert_eq!(starts.get(), stops.get());
        println!(
            "{{\"samples\":{:?},\"starts\":{},\"stops\":{}}}",
            samples,
            starts.get(),
            stops.get()
        );
    });
}
