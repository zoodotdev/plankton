use plankton::{
    Binding, BindingOptions, Facet, Lease, LeaseAction, Precedence, Registry, RegistryError,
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

fn publish(feed: &mut Lease<&'static str>, scope: &'static str, present: bool) {
    let status = match feed.move_scope(scope, present) {
        LeaseAction::Start => "connected",
        LeaseAction::Keep => "still live",
        LeaseAction::Stop => "disconnected",
        LeaseAction::Idle => "offline",
    };
    let event = if present { "joins" } else { "leaves" };
    println!("{scope} {event} | Solar feed {status}");
}

fn main() -> Result<(), RegistryError> {
    futures_lite::future::block_on(async {
        let mut app = Registry::new();
        let mut feed = Lease::default();
        for (scope, present, solar_surplus) in [
            ("Courtyard", true, false),
            ("Bike co-op", true, true),
            ("Courtyard", false, false),
        ] {
            let mut extensions =
                vec![notice("Seed swap in the courtyard", Precedence::Default).into()];
            if solar_surplus {
                extensions.push(
                    notice("Surplus solar! Charge your bike for free", Precedence::High).into(),
                );
            }
            app.configure(extensions).await?;
            publish(&mut feed, scope, present);
            println!("{}", app.get::<Notices>().join(", "));
        }
        publish(&mut feed, "Bike co-op", false);
        app.dispose().await
    })
}
