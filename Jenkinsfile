pipeline {
  agent { label 'travelmemory-srilekha' }          // never the built-in node

  options {
    timestamps()
    timeout(time: 40, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '15'))
    disableConcurrentBuilds()                     // two pushes never race
  }

  environment {
    AWS_REGION    = 'ap-south-1'
    ACCOUNT_ID    = '550959117043'
    REGISTRY      = "$550959117043.dkr.ecr.${AWS_REGION}.amazonaws.com"
    BACKEND_REPO  = 'travelmemory-backend'
    FRONTEND_REPO = 'travelmemory-frontend'
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
        script {
          env.GIT_SHA   = sh(script: 'git rev-parse --short=7 HEAD', returnStdout: true).trim()
          env.IMAGE_TAG = "${env.BUILD_NUMBER}-${env.GIT_SHA}"      // e.g. 42-a1b2c3d
        }
        sh 'echo "Building $IMAGE_TAG on $(hostname)"'
      }
    }
  }
}