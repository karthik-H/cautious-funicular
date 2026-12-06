import { prisma } from "../../lib/prisma.js";
import { notFound } from "../../lib/errors.js";

export function listInventory() {
  return prisma.inventory.findMany({
    select: {
      productId: true,
      quantity: true,
      updatedAt: true,
      product: { select: { name: true } },
    },
    orderBy: { product: { createdAt: "asc" } },
  });
}

export async function restock(productId: string, quantity: number, adminId: string) {
  return prisma.$transaction(async (tx) => {
    // Atomic increment: concurrent restocks never overwrite each other.
    const updated = await tx.inventory.updateMany({
      where: { productId },
      data: { quantity: { increment: quantity } },
    });
    if (updated.count === 0) throw notFound("Product not found");

    await tx.stockMovement.create({
      data: { productId, userId: adminId, change: quantity, type: "RESTOCK" },
    });

    return tx.inventory.findUniqueOrThrow({
      where: { productId },
      select: { productId: true, quantity: true, updatedAt: true },
    });
  });
}

export function listMovements(productId: string) {
  return prisma.stockMovement.findMany({
    where: { productId },
    orderBy: { createdAt: "desc" },
  });
}
