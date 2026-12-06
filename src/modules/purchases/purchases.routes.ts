import { Router } from "express";
import { z } from "zod";
import { authenticate, currentUser, requireRole } from "../../middleware/auth.js";
import { parse } from "../../middleware/validate.js";
import { listAllPurchases, listPurchasesForUser, purchase } from "./purchases.service.js";

export const purchasesRouter = Router();

purchasesRouter.use(authenticate);

const purchaseSchema = z.object({
  productId: z.string().min(1),
  quantity: z.number().int().positive().max(10_000),
});

purchasesRouter.post("/", requireRole("CUSTOMER"), async (req, res) => {
  const { productId, quantity } = parse(purchaseSchema, req.body);
  res.status(201).json(await purchase(currentUser(req).id, productId, quantity));
});

purchasesRouter.get("/me", requireRole("CUSTOMER"), async (req, res) => {
  res.json(await listPurchasesForUser(currentUser(req).id));
});

purchasesRouter.get("/", requireRole("ADMIN"), async (_req, res) => {
  res.json(await listAllPurchases());
});
