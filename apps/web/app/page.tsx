import { Button } from "@/components/ui/button";

export default function Home() {
  return (
    <main className="mx-auto max-w-2xl p-8">
      <h1 className="text-2xl font-semibold">Offerlens</h1>
      <p className="mt-2 text-muted-foreground">Your job search, as data.</p>
      <Button className="mt-6" disabled>
        Sign in · coming soon
      </Button>
    </main>
  );
}
