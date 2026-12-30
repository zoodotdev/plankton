use plankton::{
    Binding, BindingOptions, Dependencies, Facet, Factory, Instance, Precedence, Registry,
    RegistryError, slot,
};

struct Notices;

impl Facet for Notices {
    type Input = &'static str;
    type Output = Vec<Self::Input>;

    fn combine(values: Self::Output) -> Self::Output {
        values
    }
}

fn notice(message: &'static str, precedence: Precedence) -> Binding {
    Binding::with_options::<Notices>(
        move || message,
        BindingOptions {
            key: Some("marquee".into()),
            precedence,
        },
    )
}

fn main() -> Result<(), RegistryError> {
    futures_lite::future::block_on(async {
        let grid = Factory::new(Dependencies::none(), |(), _| {
            Ok(Instance::new(()).on_start_with_cleanup(|| {
                println!("Microgrid connected");
                Ok(|| {
                    println!("Microgrid disconnected");
                    Ok(())
                })
            }))
        });
        let feed = Factory::new(grid.dependency("grid"), |_, _| {
            Ok(Instance::new(true).on_start_with_cleanup(|| {
                println!("Solar feed connected");
                Ok(|| {
                    println!("Solar feed disconnected");
                    Ok(())
                })
            }))
        });
        let courtyard = Factory::new(feed.dependency("solar"), |surplus, _| {
            let message = if *surplus {
                "Seed swap in the courtyard"
            } else {
                "Seed swap indoors"
            };
            Ok(Instance::new(()).with_children(vec![notice(message, Precedence::Default).into()]))
        });
        let bikes = Factory::new(feed.dependency("solar"), |surplus, _| {
            let mut items = vec![];
            if *surplus {
                items.push(
                    notice("Surplus solar! Charge your bike for free", Precedence::High).into(),
                );
            }
            Ok(Instance::new(()).with_children(items))
        });

        let neighborhood = slot(vec![courtyard.clone().into()]);
        let mut app = Registry::new();
        app.configure(vec![neighborhood.clone().into()]).await?;
        println!("{}", app.get::<Notices>().join(", "));
        app.replace(&neighborhood, vec![courtyard.clone().into(), bikes.into()])
            .await?;
        println!("{}", app.get::<Notices>().join(", "));
        app.replace(&neighborhood, vec![courtyard.into()]).await?;
        println!("{}", app.get::<Notices>().join(", "));
        app.replace(&neighborhood, vec![]).await?;
        app.dispose().await
    })
}
