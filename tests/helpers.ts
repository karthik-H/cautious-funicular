import bcrypt from "bcryptjs";
import request from "supertest";
import { createApp } from "../src/app.js";
import { prisma } from "../src/lib/prisma.js";
import { signToken } from "../src/lib/jwt.js";

export const app = createApp();
export const api = () => request(app);

export async function resetDb() {
  await prisma.stockMovement.deleteMany();
  await prisma.purchase.deleteMany();
  await prisma.inventory.deleteMany();
  await prisma.product.deleteMany();
  await prisma.user.deleteMany();
}

let counter = 0;

export async function createUser(role: "CUSTOMER" | "ADMIN" = "CUSTOMER") {
  counter += 1;
  const user = await prisma.user.create({
    data: {
      name: `${role} ${counter}`,
      email: `${role.toLowerCase()}${counter}@test.dev`,
      passwordHash: await bcrypt.hash("password123", 4),
      role,
    },
  });
  return { user, token: signToken({ sub: user.id, role: user.role }) };
}

export async function createProduct(quantity = 0) {
  counter += 1;
  return prisma.product.create({
    data: {
      name: `Product ${counter}`,
      description: "Test product",
      inventory: { create: { quantity } },
    },
  });
}

export const bearer = (token: string) => ({ Authorization: `Bearer ${token}` });
