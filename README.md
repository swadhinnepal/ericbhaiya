# Heme

Heme is an iPhone app that shows where a portable generator's carbon monoxide (CO) would go before you run it.
You scan your home with the iPhone's LiDAR, place the generator on the plan or in the yard, and Heme estimates
how much CO each room would get, using the local wind forecast and a small AI model trained on NIST CONTAM
airflow simulations. (In the code it still has its old name, GenSpot.)

**Every test result here is a computer simulation, not a measurement. Heme is not a CO alarm: working CO alarms
are always needed.**

## What's in this repo

| Folder | What is there |
|---|---|
| [`co-app/`](co-app/) | Everything for Heme. Start with [`co-app/README.md`](co-app/README.md) |
| `co-app/ios/` | The SwiftUI iPhone app, its tests and the Xcode project |
| `co-app/pipeline/`, `co-app/model/` | The physics simulations, model training and every validation test |
| `co-app/data/` | Simulation data (houses, sweeps, room features) |
| `co-app/docs/` | How it works, judge Q&A, AI tools log, submission PDF mocks and plans |
| `co-app/design/` | The Heme design board and preview renders |
| `Moved chats/` | Older material from another chat (scam text explainer) |

## Large data files (Git LFS)

All `.parquet` data files (about 1.3 GB in total, several over GitHub's 100 MB limit) are stored with
[Git LFS](https://git-lfs.com). To download them after cloning:

```
git lfs install
git clone https://github.com/Eric000-coder/heme.git
```

Without Git LFS the `.parquet` files show up as small text pointers instead of data.
