use plankton_rust::{Dependencies, Factory, Instance, Registry, slot};
use std::{cell::RefCell, rc::Rc};

#[test]
fn failed_start_does_not_pin_a_retry_and_duplicate_roots_release_once() {
    futures_lite::future::block_on(async {
        let trace = Rc::new(RefCell::new(Vec::new()));
        let events = trace.clone();
        let feed = Factory::new(Dependencies::none(), move |(), _| {
            let events = events.clone();
            Ok(Instance::new(()).on_start_with_cleanup(move || {
                events.borrow_mut().push("start");
                if events.borrow().len() == 1 {
                    return Err("offline".into());
                }
                let events = events.clone();
                Ok(move || {
                    events.borrow_mut().push("stop");
                    Ok(())
                })
            }))
        });
        let mut a = Registry::new();
        let mut b = Registry::new();
        assert!(a.configure(vec![feed.clone().into()]).await.is_err());
        b.configure(vec![feed.clone().into(), feed.clone().into()])
            .await
            .unwrap();
        assert_eq!(*trace.borrow(), ["start", "start"]);
        b.configure(vec![]).await.unwrap();
        assert_eq!(*trace.borrow(), ["start", "start", "stop"]);
        b.configure(vec![feed.into()]).await.unwrap();
        a.dispose().await.unwrap();
        b.dispose().await.unwrap();
        assert_eq!(*trace.borrow(), ["start", "start", "stop", "start", "stop"]);
    });
}

#[test]
fn simultaneous_handoff_does_not_restart_the_common_dependency() {
    futures_lite::future::block_on(async {
        let trace = Rc::new(RefCell::new(Vec::new()));
        let events = trace.clone();
        let feed = Factory::new(Dependencies::none(), move |(), _| {
            let events = events.clone();
            Ok(Instance::new(()).on_start_with_cleanup(move || {
                events.borrow_mut().push("start");
                Ok(move || {
                    events.borrow_mut().push("stop");
                    Ok(())
                })
            }))
        });
        let board = || Factory::new(feed.dependency("feed"), |_, _| Ok(Instance::new(())));
        let root = slot(vec![board().into()]);
        let mut app = Registry::new();
        app.configure(vec![root.clone().into()]).await.unwrap();
        app.replace(&root, vec![board().into()]).await.unwrap();
        assert_eq!(*trace.borrow(), ["start"]);
        app.replace(&root, vec![]).await.unwrap();
        assert_eq!(*trace.borrow(), ["start", "stop"]);
    });
}
