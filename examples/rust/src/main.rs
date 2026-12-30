use plankton::{Binding, BindingOptions, Facet, Factory, Precedence, Registry, RegistryError};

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
        let feed = Factory::leased("Solar feed", |&name| {
            println!("{name} connected");
            Ok(move || {
                println!("{name} disconnected");
                Ok(())
            })
        });
        let seed_swap = || notice("Seed swap in the courtyard", Precedence::Default).into();
        let charging = notice("Surplus solar! Charge your bike for free", Precedence::High);

        let mut courtyard = Registry::new();
        let mut bikes = Registry::new();
        courtyard
            .configure(vec![feed.clone().into(), seed_swap()])
            .await?;
        println!("Courtyard | {}", courtyard.get::<Notices>().join(", "));

        bikes
            .configure(vec![feed.clone().into(), seed_swap(), charging.into()])
            .await?;
        println!("Bike co-op | {}", bikes.get::<Notices>().join(", "));

        courtyard.dispose().await?;
        bikes.configure(vec![feed.into(), seed_swap()]).await?;
        println!("Bike co-op | {}", bikes.get::<Notices>().join(", "));
        bikes.dispose().await
    })
}
