import { prisma } from "../../lib/prisma.js";
import { notFound } from "../../lib/errors.js";

const productWithStock = {
  id: true,
  name: true,
  description: true,
  createdAt: true,
  updatedAt: true,
  inventory: { select: { quantity: true } },
} as const;

type ProductRow = {
  id: string;
  name: string;
  description: string;
  createdAt: Date;
  updatedAt: Date;
  inventory: { quantity: number } | null;
};

function toDto({ inventory, ...product }: ProductRow) {
  return { ...product, quantityAvailable: inventory?.quantity ?? 0 };
}

export async function listProducts() {
  const rows = await prisma.product.findMany({ select: productWithStock, orderBy: { createdAt: "asc" } });
  return rows.map(toDto);
}

export async function getProduct(id: string) {
  const row = await prisma.product.findUnique({ where: { id }, select: productWithStock });
  if (!row) throw notFound("Product not found");
  return toDto(row);
}

export async function createProduct(input: { name: string; description: string }) {
  // Every product gets an inventory row, starting at 0 until an admin restocks it.
  const row = await prisma.product.create({
    data: { ...input, inventory: { create: { quantity: 0 } } },
    select: productWithStock,
  });
  return toDto(row);
}

export async function updateProduct(id: string, input: { name?: string; description?: string }) {
  await getProduct(id);
  const row = await prisma.product.update({ where: { id }, data: input, select: productWithStock });
  return toDto(row);
}

export async function deleteProduct(id: string) {
  await getProduct(id);
  await prisma.product.delete({ where: { id } });
}
