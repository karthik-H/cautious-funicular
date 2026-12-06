import bcrypt from "bcryptjs";
import { prisma } from "../src/lib/prisma.js";

async function main() {
  const email = (process.env.SEED_ADMIN_EMAIL ?? "admin@example.com").toLowerCase();
  const password = process.env.SEED_ADMIN_PASSWORD ?? "admin12345";

  await prisma.user.upsert({
    where: { email },
    update: {},
    create: { name: "Admin", email, role: "ADMIN", passwordHash: await bcrypt.hash(password, 10) },
  });

  if ((await prisma.product.count()) === 0) {
    const samples = [
      { name: "Wireless Mouse", description: "Ergonomic 2.4GHz wireless mouse", quantity: 50 },
      { name: "Mechanical Keyboard", description: "Tenkeyless keyboard with brown switches", quantity: 20 },
      { name: "USB-C Hub", description: "7-in-1 hub with HDMI and card reader", quantity: 0 },
    ];
    for (const { quantity, ...product } of samples) {
      await prisma.product.create({ data: { ...product, inventory: { create: { quantity } } } });
    }
  }

  console.log(`Seeded admin user: ${email}`);
}

main().finally(() => prisma.$disconnect());
